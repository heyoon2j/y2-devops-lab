# frozen_string_literal: true
# Uses only Ruby stdlib bundled with openvox-agent. No Python or extra gems.
require 'json'
require 'yaml'
require 'optparse'
require 'fileutils'
require 'tempfile'
require 'open3'
require 'timeout'
require 'socket'
require 'openssl'
require 'time'
require 'etc'

module Bootstrap
  ROOT = File.expand_path('..', __dir__)
  CONFIG = File.join(ROOT, 'config')
  ANSWERS = '/etc/foreman-installer/scenarios.d/foreman-answers.yaml'
  SCENARIO = '/etc/foreman-installer/scenarios.d/foreman.yaml'
  SSL = '/etc/puppetlabs/puppet/ssl'
  CA = '/etc/puppetlabs/puppetserver/ca'
  PUPPET_CONF = '/etc/puppetlabs/puppet/puppet.conf'
  LOGDIR = '/var/log/foreman-openvox-bootstrap'

  def self.yaml(text)
    document = Psych.parse(text)
    inspect_node = lambda do |node|
      if node.is_a?(Psych::Nodes::Mapping)
        keys = node.children.each_slice(2).map { |key, _| key.value }
        raise 'Duplicate YAML keys' unless keys.uniq == keys
      end
      (node.respond_to?(:children) ? node.children : nil)&.each { |child| inspect_node.call(child) }
    end
    inspect_node.call(document)
    result = YAML.safe_load(text, permitted_classes: [Symbol], aliases: false)
    raise 'Expected YAML mapping' unless result.is_a?(Hash)
    result
  end

  def self.merge(existing, overlay)
    existing.merge(overlay) { |_key, old, new_value| old.is_a?(Hash) && new_value.is_a?(Hash) ? merge(old, new_value) : new_value }
  end

  def self.ini(text)
    result = {}; section = nil
    text.each_line do |line|
      stripped = line.strip
      next if stripped.empty? || stripped.start_with?('#', ';')
      if (match = stripped.match(/\A\[([a-zA-Z0-9_]+)\]\z/))
        section = match[1]
        raise 'Duplicate INI section' if result.key?(section)
        result[section] = {}
      elsif section && (match = stripped.match(/\A([a-zA-Z0-9_]+)\s*=\s*(.*?)\z/))
        raise 'Duplicate INI setting' if result[section].key?(match[1])
        result[section][match[1]] = match[2]
      else
        raise 'Unsupported puppet.conf syntax'
      end
    end
    result
  end

  def self.merge_ini(existing, candidate)
    incoming = ini(candidate)
    raise 'Generated Agent settings must contain only [main]' unless incoming.keys == ['main']
    current = ini(existing)
    current.each do |section, settings|
      raise "Conflicting puppet.conf section: #{section}" if section != 'main' && !(settings.keys & incoming['main'].keys).empty?
    end
    current['main'] = (current['main'] || {}).merge(incoming['main'])
    current.map { |name, settings| "[#{name}]\n" + settings.map { |key, value| "#{key} = #{value}\n" }.join }.join("\n")
  end

  # Bounded commands; timeout terminates the process group, including children.
  def self.run(argv, seconds: 3600, log: nil)
    pid = nil; output = ''
    options = { pgroup: true }
    if log
      File.open(log, File::WRONLY | File::CREAT | File::TRUNC, 0o600) do |handle|
        handle.chmod(0o600)
        pid = Process.spawn(*argv, **options, out: handle, err: handle)
        Timeout.timeout(seconds) { _child, status = Process.wait2(pid); raise "Command failed; inspect root-only #{log}" unless status.success? }
      end
    else
      Open3.popen2e(*argv, **options) do |stdin, stream, waiter|
        pid = waiter.pid; stdin.close
        begin
          Timeout.timeout(seconds) do
            output = stream.read
            raise "Command failed: #{argv[0]}" unless waiter.value.success?
          end
        rescue Timeout::Error
          begin Process.kill('KILL', -pid); rescue Errno::ESRCH; end
          raise
        end
      end
    end
    output
  rescue Timeout::Error
    begin Process.kill('KILL', -pid) if pid; rescue Errno::ESRCH; end
    begin Process.wait(pid) if pid; rescue Errno::ECHILD; end
    raise "Command timed out: #{argv[0]}"
  end

  def self.atomic(path, content, mode)
    raise "Refusing symlink: #{path}" if File.symlink?(path)
    FileUtils.mkdir_p(File.dirname(path))
    Tempfile.create('.bootstrap-', File.dirname(path)) do |file|
      file.chmod(mode); file.write(content); file.flush; file.fsync
      File.rename(file.path, path)
    end
  end

  class Plan
    attr_reader :cfg, :action, :errors, :operations, :config_root
    def initialize(cfg, action, config_root: CONFIG, host_name: nil)
      @cfg, @action, @config_root = cfg.dup, action, config_root
      @errors = []; @operations = []
      resolve_server_identity(host_name) unless action == 'agent-config'
    end
    def resolve_server_identity(host_name)
      keys = %w[host_fqdn puppet_certname].select { |key| cfg[key].is_a?(String) && cfg[key].include?('{host_name}') }
      return if keys.empty?
      # Use the local short hostname, never an environment variable or a shell expression.
      name = host_name.nil? ? Bootstrap.run(['hostname', '-s'], seconds: 10).strip : host_name
      unless name.is_a?(String) && /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/.match?(name)
        errors << 'Local short hostname must be one lowercase DNS label before expanding {host_name}'
        return
      end
      keys.each { |key| cfg[key] = cfg[key].gsub('{host_name}', name) }
    rescue StandardError => error
      errors << "Cannot resolve local hostname: #{error.message}"
    end
    def get(key)
      key.split('.').reduce(cfg) { |value, name| value.is_a?(Hash) ? value[name] : nil }
    end
    def need(key, pattern)
      value = get(key)
      unless value.is_a?(String) && pattern.match?(value)
        errors << "Set valid #{key}"; return "<unset:#{key}>"
      end
      value
    end
    def host(key)
      value = need(key, /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9-]+\z/)
      errors << "Replace example hostname: #{key}" if value.end_with?('.example.internal', '.example.com', '.invalid')
      value
    end
    def ca_enabled
      return true unless cfg.key?('ca_enabled') # Existing private inputs retain their previous behavior.
      value = get('ca_enabled')
      unless value == true || value == false
        errors << 'Set ca_enabled to a JSON Boolean'
        return false
      end
      value
    end
    def server_certificate_names(v)
      additional = get('server_certificate_sans') || []
      unless additional.is_a?(Array) && additional.all? { |name| name.is_a?(String) && /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9-]+\z/.match?(name) }
        errors << 'Set server_certificate_sans to an array of DNS names'
        additional = []
      end
      [v['host_fqdn'], v['puppet_certname'], v['puppet_fqdn'], v['ca_fqdn'], v['foreman_fqdn'], v['foreman_service_fqdn'], *additional].uniq
    end
    def ca_port
      value = get('ca_port')
      value = 28140 if value.nil?
      unless value.is_a?(Integer) && (1..65535).cover?(value)
        errors << 'Set ca_port to an integer between 1 and 65535'
        return 28140
      end
      value
    end
    def platform
      id, version, arch = get('os.id'), get('os.version'), get('os.architecture')
      allowed = { 'ubuntu' => %w[22.04 24.04 26.04], 'rocky' => %w[8 9], 'amzn' => %w[2 2023] }
      errors << 'Unsupported OS/version' unless allowed.fetch(id, []).include?(version)
      errors << 'Unsupported architecture' unless %w[x86_64 aarch64].include?(arch)
      errors << 'Management server requires Rocky 9 x86_64' unless action == 'agent-config' || [id, version, arch] == %w[rocky 9 x86_64]
    end
    # Native service settings are built from validated JSON values and shared defaults.
    def agent_settings(v)
      { 'server' => v['puppet_fqdn'], 'ca_server' => v['ca_fqdn'], 'ca_port' => v['ca_port'].to_s,
        'certname' => v['certname'], 'environment' => v['puppet_environment'],
        'certificate_revocation' => 'chain', 'runinterval' => '30m', 'splay' => 'true', 'splaylimit' => '30m',
        'usecacheonfailure' => 'false', 'use_cached_catalog' => 'false', 'report' => 'true', 'show_diff' => 'false',
        'waitforcert' => '0', 'http_connect_timeout' => '30', 'http_read_timeout' => '120' }
    end
    def server_answers(v)
      {
        'foreman' => {
          'server_port' => 80, 'ssl' => true, 'server_ssl_port' => 443, 'server_ssl_verify_client' => 'optional',
          'db_manage' => true, 'db_host' => 'localhost', 'servername' => v['foreman_fqdn'],
          'serveraliases' => [v['host_fqdn'], v['foreman_service_fqdn']],
          'foreman_url' => 'https://' + v['foreman_fqdn'],
          'server_ssl_ca' => v['ca_cert'], 'server_ssl_cert' => v['host_cert'], 'server_ssl_key' => v['host_key']
        },
        'foreman::plugin::puppet' => true,
        'puppet' => {
          'client_package' => 'openvox-agent', 'server_package' => 'openvox-server', 'manage_packages' => false,
          'server' => true, 'server_ca' => ca_enabled, 'autosign' => false,
          'dns_alt_names' => server_certificate_names(v), 'ca_server' => v['ca_fqdn'], 'ca_port' => v['ca_port'],
          'runmode' => 'none', 'server_certname' => v['puppet_certname'], 'client_certname' => v['puppet_certname'],
          'ssldir' => SSL, 'server_ssl_dir' => SSL, 'server_ssl_key_manage' => true,
          'server_foreman' => true, 'server_foreman_facts' => true, 'server_reports' => ['foreman'],
          'server_foreman_url' => 'https://' + v['foreman_service_fqdn'] + ':7443',
          'server_foreman_ssl_ca' => v['puppet_ca_cert'], 'server_foreman_ssl_cert' => v['puppet_host_cert'],
          'server_foreman_ssl_key' => v['puppet_host_key']
        },
        'foreman_proxy' => {
          'foreman_base_url' => 'https://' + v['foreman_service_fqdn'] + ':7443', 'ssl' => true, 'http' => false,
          'ssl_ca' => v['proxy_ca_cert'], 'ssl_cert' => v['proxy_host_cert'], 'ssl_key' => v['proxy_host_key'],
          'puppet' => true, 'puppetca' => true, 'puppetca_provider' => 'puppetca_http_api',
          'puppet_url' => 'https://' + v['ca_fqdn'] + ':' + v['ca_port'].to_s,
          'puppet_ssl_ca' => v['proxy_puppet_ca_cert'], 'puppet_ssl_cert' => v['proxy_puppet_host_cert'],
          'puppet_ssl_key' => v['proxy_puppet_host_key'], 'register_in_foreman' => false,
          'dns' => false, 'dhcp' => false, 'tftp' => false
        }
      }
    end
    def version_policy
      @version_policy ||= JSON.parse(File.read(File.join(config_root, 'version.json')))
    end
    def version_matches?(policy, actual)
      return false unless policy.is_a?(String) && actual.is_a?(String) && /\A[0-9][A-Za-z0-9.+:~_-]*\z/.match?(actual)
      return /\A16\.[0-9]+(?:\.[0-9]+)?(?:-[A-Za-z0-9.+:~_-]+)?\z/.match?(actual) if policy == '16.*'
      policy.include?('-') ? actual == policy : (actual == policy || actual.start_with?(policy + '-'))
    end
    def package_version(package)
      get('package_versions.' + package) || version_policy.fetch('server', {})[package]
    end
    def packages
      ['foreman.json', 'openvox-server.json'].flat_map { |name| JSON.parse(File.read(File.join(config_root, 'server', 'package-lists', name))) }
    end
    def service_directory(key, fallback)
      path = get('service_tls_paths.' + key) || fallback
      unless path.is_a?(String) && %r{\A/[A-Za-z0-9_./-]+\z}.match?(path) && !path.split('/').any? { |part| %w[. ..].include?(part) } && path != '/' && ![SSL, CA].any? { |source| path == source || path.start_with?(source + '/') }
        errors << "Set a safe absolute service_tls_paths.#{key} outside the original CA/SSL stores"
        return fallback
      end
      path.sub(%r{/+\z}, '')
    end
    def service_tls
      if cfg.key?('tls')
        # Explicit legacy/custom PKI input only; current server.json uses the built-in CA.
        tls = %w[ca_cert host_cert host_key].to_h { |key| [key, need('tls.' + key, %r{\A/[A-Za-z0-9_./-]+\z})] }
        return tls.merge(tls.transform_keys { |key| 'proxy_' + key }, tls.transform_keys { |key| 'puppet_' + key },
                         'proxy_puppet_ca_cert' => File.join(SSL, 'certs/ca.pem'),
                         'proxy_puppet_host_cert' => File.join(SSL, 'certs', host('puppet_certname') + '.pem'),
                         'proxy_puppet_host_key' => File.join(SSL, 'private_keys', host('puppet_certname') + '.pem'))
      end
      name = host('puppet_certname')
      foreman_dir = service_directory('foreman_directory', '/etc/pki/tls')
      proxy_dir = service_directory('proxy_directory', '/etc/foreman-proxy')
      {
        'ca_cert' => File.join(foreman_dir, 'certs/foreman-openvox-ca.pem'),
        'host_cert' => File.join(foreman_dir, 'certs/foreman-openvox.pem'),
        'host_key' => File.join(foreman_dir, 'private/foreman-openvox.key'),
        'proxy_ca_cert' => File.join(proxy_dir, 'openvox-ca.pem'),
        'proxy_host_cert' => File.join(proxy_dir, 'openvox-cert.pem'),
        'proxy_host_key' => File.join(proxy_dir, 'openvox-key.pem'),
        'proxy_puppet_ca_cert' => File.join(proxy_dir, 'openvox-ca.pem'),
        'proxy_puppet_host_cert' => File.join(proxy_dir, 'openvox-cert.pem'),
        'proxy_puppet_host_key' => File.join(proxy_dir, 'openvox-key.pem'),
        'puppet_ca_cert' => File.join(SSL, 'certs/ca.pem'),
        'puppet_host_cert' => File.join(SSL, 'certs', name + '.pem'),
        'puppet_host_key' => File.join(SSL, 'private_keys', name + '.pem')
      }
    end
    def values
      result = {}
      %w[host_fqdn foreman_fqdn foreman_service_fqdn puppet_fqdn puppet_certname ca_fqdn].each { |key| result[key] = host(key) }
      result['ca_port'] = ca_port
      result
    end
    def build
      platform
      if action == 'agent-config'
        env = get('puppet_environment')
        errors << 'Environment must be development or production' unless %w[development production].include?(env)
        %w[deploy_env team dr_site tls].each { |key| errors << "Remove legacy #{key}; central parameters/internal CA are used" if cfg.key?(key) }
        fingerprint = need('puppet_ca_fingerprint', /\A(?:[A-Fa-f0-9]{2}:){31}[A-Fa-f0-9]{2}\z/)
        v = { 'puppet_fqdn' => host('puppet_fqdn'), 'ca_fqdn' => host('ca_fqdn'), 'certname' => host('certname'), 'puppet_environment' => env, 'ca_port' => ca_port }
        text = "[main]\n" + agent_settings(v).map { |key, value| "#{key} = #{value}\n" }.join
        settings = Bootstrap.ini(text)
        raise 'Generated Agent settings must contain only [main]' unless settings.keys == ['main']
        { 'server' => v['puppet_fqdn'], 'ca_server' => v['ca_fqdn'], 'ca_port' => v['ca_port'].to_s, 'certname' => v['certname'], 'environment' => env,
          'waitforcert' => '0', 'usecacheonfailure' => 'false', 'certificate_revocation' => 'chain' }.each do |key, value|
          errors << "Required Agent setting: #{key}" unless settings['main'][key] == value
        end
        operations << { type: 'puppetconf', content: text, path: PUPPET_CONF, source: 'json' }
        operations << { type: 'bootstrap_instructions', ca_fingerprint: fingerprint,
                        argv: ['/opt/puppetlabs/bin/puppet', 'ssl', 'bootstrap', '--ca-fingerprint', fingerprint, '--waitforcert', '0'],
                        automatic_execution: false }
      else
        v = values
        errors << 'Use ca_mode=internal_primary for the built-in CA' unless get('ca_mode') == 'internal_primary'
        enabled = ca_enabled
        certificate_names = server_certificate_names(v)
        errors << 'Remove legacy installer argument lists; use JSON installation inputs' if cfg.key?('installer')
        packages.each do |package|
          policy = version_policy.fetch('server', {})[package]
          valid = policy.is_a?(String) && (policy == '16.*' || /\A[0-9][A-Za-z0-9.+:~_-]*\z/.match?(policy))
          errors << "Set valid server.#{package} in config/version.json" unless valid
          pin = package_version(package)
          if get('package_versions.' + package) && !version_matches?(policy, pin)
            errors << "Legacy package_versions.#{package} conflicts with config/version.json"
          end
          errors << 'PostgreSQL 16 stream is required' if package == 'postgresql-server' && !(pin.is_a?(String) && pin.start_with?('16.'))
        end
        if action == 'ca-init'
          if enabled
            operations << { type: 'ca_init', argv: ['/opt/puppetlabs/bin/puppetserver', 'ca', 'setup', '--certname', v['puppet_certname'],
                                                   '--subject-alt-names', certificate_names.join(',')],
                            path: CA, existing_ca: 'verify and preserve; never regenerate' }
          else
            errors << 'CA initialization is disabled on Standby; reuse the existing CA and shared server identity'
          end
        else
          tls = service_tls
          v.merge!(tls)
          overlay = server_answers(v)
          required = { 'puppet' => { 'server' => true, 'server_ca' => ca_enabled, 'autosign' => false, 'manage_packages' => false,
                                     'client_package' => 'openvox-agent', 'server_package' => 'openvox-server',
                                     'ca_server' => v['ca_fqdn'], 'ca_port' => v['ca_port'],
                                     'server_foreman_url' => 'https://' + v['foreman_service_fqdn'] + ':7443' },
                       'foreman' => { 'db_manage' => true, 'ssl' => true, 'server_port' => 80, 'server_ssl_port' => 443, 'server_ssl_verify_client' => 'optional' },
                       'foreman_proxy' => { 'puppetca' => true, 'puppet_url' => 'https://' + v['ca_fqdn'] + ':' + v['ca_port'].to_s, 'foreman_base_url' => 'https://' + v['foreman_service_fqdn'] + ':7443' } }
          required.each do |mod, entries|
            entries.each { |key, value| errors << "Required answers setting: #{mod}.#{key}" unless overlay.fetch(mod, {})[key] == value }
          end
          aliases = overlay.fetch('foreman', {})['serveraliases']
          [v['host_fqdn'], v['foreman_service_fqdn']].each do |name|
            errors << 'Keep host and internal service DNS aliases on the Foreman vhost' unless aliases.is_a?(Array) && aliases.include?(name)
          end
          overlay.each_value do |settings|
            next unless settings.is_a?(Hash)
            errors << 'Keep credentials out of generated answers' if settings.keys.any? { |key| key.match?(/password|oauth_consumer_(key|secret)/) }
          end
          operations << { type: 'installer', path: ANSWERS, argv: ['foreman-installer', '--scenario', 'foreman'], answers_overlay: overlay,
                          sources: ['json'], service_tls: tls, internal_tls: !cfg.key?('tls'), apply_supported: enabled }
        end
      end
      self
    end
  end

  def self.verify_target(cfg)
    release = File.read('/etc/os-release').lines.filter_map { |line| line.strip.split('=', 2) if line.include?('=') }.to_h
    id = release['ID'].delete('"'); version = release['VERSION_ID'].delete('"')
    version = version.split('.').first if id == 'rocky'
    arch = run(['uname', '-m'], seconds: 10).strip
    raise 'Target OS does not match input' unless [id, version, arch] == cfg['os'].values_at('id', 'version', 'architecture')
  end

  def self.verify_pair(cert_path, key_path, ca_path, names, owners: [0])
    cert = OpenSSL::X509::Certificate.new(File.read(cert_path))
    key = OpenSSL::PKey.read(File.read(key_path))
    raise 'Certificate/private key mismatch' unless cert.check_private_key(key)
    stat = File.stat(key_path)
    raise 'Private key must have an approved owner, no group write/execute and no other access' unless owners.include?(stat.uid) && (stat.mode & 0o037).zero?
    run(['openssl', 'verify', '-CAfile', ca_path, cert_path], seconds: 30)
    names.uniq.each { |name| run(['openssl', 'x509', '-in', cert_path, '-noout', '-checkhost', name], seconds: 30) }
  end

  def self.publish_service_tls(tls, owner_uid: 0, owner_gid: 0, proxy_gid: nil, restorecon: '/usr/sbin/restorecon')
    # Leaf identity from the built-in CA, never the CA signing key.
    proxy_gid ||= Etc.getgrnam('foreman-proxy').gid
    raise 'Install policycoreutils (restorecon) before publishing service certificates' unless File.executable?(restorecon)
    copies = {
      'ca_cert' => ['puppet_ca_cert', 0o644, owner_gid], 'host_cert' => ['puppet_host_cert', 0o644, owner_gid],
      'host_key' => ['puppet_host_key', 0o600, owner_gid], 'proxy_ca_cert' => ['puppet_ca_cert', 0o640, proxy_gid],
      'proxy_host_cert' => ['puppet_host_cert', 0o640, proxy_gid], 'proxy_host_key' => ['puppet_host_key', 0o640, proxy_gid]
    }
    copies.each_key do |key|
      path = tls.fetch(key)
      ancestor = path
      loop do
        raise 'Refusing symlink service TLS path' if File.symlink?(ancestor)
        if key.start_with?('proxy_') && File.directory?(ancestor)
          st = File.stat(ancestor)
          raise 'Proxy TLS parent must be traversable by the foreman-proxy group' unless (st.mode & 0o001).positive? || (st.gid == proxy_gid && (st.mode & 0o010).positive?)
        end
        break if ancestor == '/'
        ancestor = File.dirname(ancestor)
      end
      raise 'Missing package-owned TLS directory' unless File.directory?(File.dirname(path))
      raise 'TLS directory must be root-owned and not writable by other users' unless File.stat(File.dirname(path)).uid == owner_uid && (File.stat(File.dirname(path)).mode & 0o022).zero?
    end
    content = %w[puppet_ca_cert puppet_host_cert puppet_host_key].to_h { |key| [key, File.binread(tls.fetch(key))] }
    copies.each do |key, (source, mode, gid)|
      atomic(tls.fetch(key), content.fetch(source), mode)
      File.chown(owner_uid, gid, tls.fetch(key))
      run([restorecon, tls.fetch(key)], seconds: 30)
    end
  end

  def self.ca_state(path)
    raise 'Refusing symlink CA directory' if File.symlink?(path)
    return :empty unless File.exist?(path)
    raise 'CA path must be a directory' unless File.directory?(path)
    return :empty if Dir.glob(File.join(path, '**', '*'), File::FNM_DOTMATCH).none? { |entry| File.file?(entry) || File.symlink?(entry) }
    required = %w[ca_key.pem ca_crt.pem ca_crl.pem serial inventory.txt signed requests]
    required.all? { |name| File.exist?(File.join(path, name)) } ? :existing : :partial
  end

  def self.verify_ca(cfg)
    required = %w[ca_key.pem ca_crt.pem ca_crl.pem serial inventory.txt signed requests]
    raise 'Incomplete/missing CA state; restore or run explicit ca-init on a fresh host' unless required.all? { |name| File.exist?(File.join(CA, name)) }
    ca = OpenSSL::X509::Certificate.new(File.read(File.join(CA, 'ca_crt.pem')))
    key = OpenSSL::PKey.read(File.read(File.join(CA, 'ca_key.pem')))
    raise 'CA key mismatch' unless ca.check_private_key(key)
    name = cfg.fetch('puppet_certname')
    # Native CA CLI creates Puppet-owned node keys; external service keys remain root-owned.
    puppet_uid = Etc.getpwnam('puppet').uid
    verify_pair(File.join(SSL, 'certs', name + '.pem'), File.join(SSL, 'private_keys', name + '.pem'),
                File.join(SSL, 'certs/ca.pem'), [cfg['host_fqdn'], cfg['puppet_certname'], cfg['puppet_fqdn'], cfg['ca_fqdn'], cfg['foreman_fqdn'], cfg['foreman_service_fqdn'], *cfg.fetch('server_certificate_sans', [])], owners: [0, puppet_uid])
    raise 'CA trust bundle differs from active CA' unless File.binread(File.join(SSL, 'certs/ca.pem')) == File.binread(File.join(CA, 'ca_crt.pem'))
  end

  def self.verify_agent_anchor(ca_file, fingerprint)
    return unless File.exist?(ca_file)
    cert = OpenSSL::X509::Certificate.new(File.read(ca_file))
    actual = OpenSSL::Digest::SHA256.hexdigest(cert.to_der).upcase
    raise 'Existing Agent CA differs from the pinned CA; explicit migration required' unless actual == fingerprint.delete(':').upcase
  end

  def self.apply(plan)
    raise plan.errors.join('; ') unless plan.errors.empty?
    if plan.action != 'agent-config' && !plan.ca_enabled
      raise 'Standby --apply is not implemented: configure shared RDS/EFS and validate CA service disablement before deployment'
    end
    raise '--apply must run as root on the target' unless Process.euid.zero?
    FileUtils.mkdir_p('/run/lock')
    File.open('/run/lock/foreman-openvox-bootstrap.lock', 'a') do |lock|
      raise 'Another bootstrap is running' unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      verify_target(plan.cfg)
      unless plan.action == 'agent-config'
        raise 'Set actual host FQDN before configure' unless run(['hostname', '-f'], seconds: 10).strip == plan.cfg['host_fqdn']
        plan.packages.each do |package|
          actual = run(['rpm', '-q', '--qf', '%{VERSION}-%{RELEASE}', package], seconds: 30).strip
          raise "Install pinned package first: #{package}" unless plan.version_matches?(plan.package_version(package), actual)
        end
      end
      plan.operations.each do |operation|
        case operation[:type]
        when 'puppetconf'
          # Do not silently migrate preissued external-PKI settings to internal CA.
          existing = File.exist?(PUPPET_CONF) ? File.read(PUPPET_CONF) : ''
          prior = ini(existing)
          ca_file = File.join(SSL, 'certs/ca.pem')
          verify_agent_anchor(ca_file, plan.cfg.fetch('puppet_ca_fingerprint'))
          old_name = prior.fetch('main', {})['certname']
          raise 'Existing Agent identity requires explicit migration' if File.exist?(ca_file) && old_name && old_name != plan.cfg['certname']
          legacy = %w[localcacert hostcert hostprivkey ssldir]
          raise 'Review existing external-PKI path overrides before internal CA configuration' if prior.values.any? { |v| !(v.keys & legacy).empty? }
          atomic(PUPPET_CONF, merge_ini(existing, operation[:content]), 0o644)
        when 'bootstrap_instructions'
          puts 'Agent settings saved. Certificate enrollment and first apply are separate; regular service was not started.'
        when 'ca_init'
          legacy = File.join(SSL, 'ca')
          raise 'Legacy CA path requires explicit migration' if File.exist?(legacy)
          state = ca_state(CA)
          raise 'Partial CA state requires recovery, not initialization' if state == :partial
          if state == :existing
            verify_ca(plan.cfg)
            puts 'Existing complete CA preserved; no initialization performed.'
          else
            raise 'Existing SSL state requires review; refusing CA initialization' if File.exist?(SSL) && Dir.glob(File.join(SSL, '**', '*')).any? { |entry| File.file?(entry) || File.symlink?(entry) }
            raise 'Stop puppetserver before first CA setup' if system('systemctl', 'is-active', '--quiet', 'puppetserver')
            help = run(['/opt/puppetlabs/bin/puppetserver', 'ca', 'setup', '--help'], seconds: 60)
            %w[--certname --subject-alt-names].each { |flag| raise "Unsupported CA CLI option: #{flag}" unless help.include?(flag) }
            run(operation[:argv], seconds: 300)
            verify_ca(plan.cfg)
            puts 'Internal CA initialized; preserve its complete state in an encrypted external backup.'
          end
        when 'installer'
          verify_ca(plan.cfg)
          tls = operation.fetch(:service_tls)
          if operation[:internal_tls]
            publish_service_tls(tls)
          else
            verify_pair(tls.fetch('host_cert'), tls.fetch('host_key'), tls.fetch('ca_cert'), [plan.cfg['host_fqdn'], plan.cfg['foreman_fqdn'], plan.cfg['foreman_service_fqdn']])
          end
          help = run(['foreman-installer', '--full-help'], seconds: 120).gsub('--[no-]', '--')
          operation[:answers_overlay].each do |mod, settings|
            prefix = mod.tr(':', '-').gsub('--', '-').tr('_', '-')
            flags = settings.is_a?(Hash) ? settings.keys.map { |key| '--' + prefix + '-' + key.tr('_', '-') } : ['--enable-' + prefix]
            flags.each { |flag| raise "Unsupported installer option: #{flag}" unless help.match?(/#{Regexp.escape(flag)}(?=[\s=|,]|$)/) }
          end
          scenario = yaml(File.read(SCENARIO))
          raise 'Unexpected scenario answers path' unless (scenario[:answer_file] || scenario[':answer_file'] || scenario['answer_file']) == ANSWERS
          raise 'Refusing symlink log directory' if File.symlink?(LOGDIR)
          FileUtils.mkdir_p(LOGDIR, mode: 0o700); File.chmod(0o700, LOGDIR)
          raise 'Refusing symlink answers' if File.symlink?(ANSWERS)
          existing = {}
          if File.exist?(ANSWERS)
            st = File.stat(ANSWERS)
            raise 'Existing answers must be root-owned 0600' unless st.uid.zero? && (st.mode & 0o077).zero?
            existing = yaml(File.read(ANSWERS))
            atomic(File.join(LOGDIR, 'answers-before-' + Time.now.utc.strftime('%Y%m%dT%H%M%S%6N') + '.yaml'), File.binread(ANSWERS), 0o600)
          end
          # Refuse changing an existing installation from external PKI implicitly.
          old = existing['puppet']
          raise 'Existing external-CA answers require explicit migration' if old.is_a?(Hash) && old['server_ca'] == false
          atomic(ANSWERS, YAML.dump(merge(existing, operation[:answers_overlay])), 0o600)
          log = File.join(LOGDIR, plan.action + '.log')
          raise 'Refusing symlink log file' if File.symlink?(log)
          run(operation[:argv], log: log)
          puts "Installer output stored in root-only #{log}"
        end
      end
    end
  end

  def self.main(argv)
    action = argv.shift
    raise 'Unknown configuration stage' unless %w[foreman-config openvox-config agent-config ca-init].include?(action)
    options = {}
    OptionParser.new do |parser|
      parser.on('--config PATH') { |path| options[:config] = path }
      parser.on('--apply') { options[:apply] = true }
    end.parse!(argv)
    raise 'Unexpected arguments' unless argv.empty?
    plan = Plan.new(JSON.parse(File.read(options.fetch(:config))), action).build
    if options[:apply]
      apply(plan)
    else
      puts JSON.pretty_generate(action: action, mode: 'plan', unresolved: plan.errors, operations: plan.operations)
    end
    0
  rescue StandardError => error
    warn "ERROR: #{error.message}"
    1
  end
end
exit(Bootstrap.main(ARGV) || 0) if $PROGRAM_NAME == __FILE__
