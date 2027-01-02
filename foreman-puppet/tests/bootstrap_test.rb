# Offline bootstrap tests. No packages, keys, /etc, services or CA initialization.
require 'json'
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'rbconfig'
require_relative '../bootstrap/lib/configure'

ROOT = File.expand_path('../bootstrap', __dir__)
FIXTURES = File.expand_path('fixtures/bootstrap', __dir__)
def check(value, message)
  raise message unless value
end

def fixture_version(policy)
  return '16.4-1.el9' if policy == '16.*'
  policy.include?('-') ? policy : policy + '-1'
end

def fixture(agent: false)
  cfg = JSON.parse(File.read(File.join(FIXTURES, agent ? 'agent.json' : 'server-rocky9.json')))
  cfg.merge!('host_fqdn' => 'mgmt.dev.internal', 'puppet_certname' => 'mgmt.dev.internal',
             'foreman_fqdn' => 'foreman.dev.internal', 'foreman_service_fqdn' => 'foreman-svc.dev.internal', 'puppet_fqdn' => 'puppet.dev.internal',
             'ca_fqdn' => 'ca.dev.internal', 'certname' => 'node.dev.internal')
  if agent
    cfg['puppet_ca_fingerprint'] = (['AB'] * 32).join(':')
  else
    cfg['tls'] = { 'ca_cert' => '/opt/pki/ca.pem', 'host_cert' => '/opt/pki/server.pem', 'host_key' => '/opt/pki/server.key' }
    cfg['repository_keys']['foreman'] = 'A' * 40
  end
  policies = JSON.parse(File.read(File.join(ROOT, 'config/version.json')))
  cfg['package_versions'].keys.each do |name|
    policy = agent ? policies['agent']['ubuntu-24.04-x86_64'] : policies['server'].fetch(name)
    cfg['package_versions'][name] = fixture_version(policy)
  end
  cfg
end

def shell_plan(action, cfg)
  Dir.mktmpdir do |dir|
    input = File.join(dir, 'input.json'); File.write(input, JSON.generate(cfg))
    out, err, status = Open3.capture3({ 'FOREMAN_BOOTSTRAP_RUBY' => RbConfig.ruby }, 'bash', File.join(ROOT, 'lib/bootstrap.sh'), action, '--config', input)
    check(status.success?, "#{action} failed: #{err}")
    JSON.parse(out)
  end
end

# One shared server input resolves local identity without mutating the input or LB names.
patterned = fixture.merge('host_fqdn' => '{host_name}.host.internal', 'puppet_certname' => '{host_name}.host.internal')
%w[server1 server2].each do |name|
  resolved = Bootstrap::Plan.new(patterned, 'openvox-config', host_name: name).build
  check(resolved.errors.empty?, "Host pattern resolution failed: #{resolved.errors}")
  expected = name + '.host.internal'
  check(resolved.cfg.values_at('host_fqdn', 'puppet_certname') == [expected, expected], 'Per-server identity did not expand')
  answers = resolved.operations.first.fetch(:answers_overlay)
  check(answers['puppet'].values_at('server_certname', 'client_certname') == [expected, expected], 'Certificate identity did not expand')
  check(answers['foreman']['serveraliases'].include?(expected), 'Resolved host alias missing')
  check(resolved.cfg['puppet_fqdn'] == patterned['puppet_fqdn'], 'Shared LB name changed')
end
check(patterned['host_fqdn'] == '{host_name}.host.internal', 'Shared input was mutated')
%w[server.example.internal -bad bad- UPPER].push('', "server1\n", 'bad;id', 'a' * 64).each do |name|
  invalid = Bootstrap::Plan.new(patterned, 'openvox-config', host_name: name).build
  check(!invalid.errors.empty?, "Invalid short hostname accepted: #{name.inspect}")
end
static = Bootstrap::Plan.new(fixture, 'openvox-config', host_name: 'bad;id').build
check(static.errors.empty?, 'Static FQDN unnecessarily depends on hostname expansion')
unknown = Bootstrap::Plan.new(patterned.merge('host_fqdn' => '{other}.host.internal'), 'openvox-config', host_name: 'server1').build
check(!unknown.errors.empty?, 'Unknown placeholder accepted')
# The normal path obtains hostname through the bounded command runner.
singleton = class << Bootstrap; self; end
original_run = Bootstrap.method(:run)
calls = []
singleton.send(:define_method, :run) do |argv, **options|
  calls << [argv, options]
  "server1\n"
end
begin
  automatic = Bootstrap::Plan.new(patterned, 'openvox-config').build
  check(automatic.errors.empty? && automatic.cfg['host_fqdn'] == 'server1.host.internal', 'Local hostname was not used')
  check(calls == [[['hostname', '-s'], { seconds: 10 }]], 'Hostname lookup is unbounded or uses a shell')
ensure
  singleton.send(:define_method, :run, original_run)
end

# ca_mode selects the supported PKI model; ca_enabled selects the CA role independently.
active_cfg = fixture.merge('ca_enabled' => true, 'puppet_certname' => 'shared.dev.internal',
                           'server_certificate_sans' => ['server1.host.internal', 'server2.host.internal'])
active_plan = Bootstrap::Plan.new(active_cfg, 'openvox-config').build
check(active_plan.errors.empty?, "Shared certificate identity rejected: #{active_plan.errors}")
check(active_plan.operations.first[:answers_overlay]['puppet']['server_ca'] == true, 'Active CA disabled')
check(active_plan.operations.first[:answers_overlay]['puppet']['dns_alt_names'].include?('server2.host.internal'), 'Installer lost the peer SAN')
shared_init = Bootstrap::Plan.new(active_cfg, 'ca-init').build
check(shared_init.errors.empty?, 'Active shared certificate init rejected')
check(shared_init.operations.first[:argv].last.split(',').include?('server2.host.internal'), 'Shared peer SAN missing from CA setup')
standby_cfg = active_cfg.merge('ca_enabled' => false)
standby_plan = Bootstrap::Plan.new(standby_cfg, 'openvox-config').build
check(standby_plan.errors.empty?, "Standby plan rejected: #{standby_plan.errors}")
check(standby_plan.operations.first[:answers_overlay]['puppet']['server_ca'] == false, 'Standby would enable the CA')
check(standby_plan.operations.first[:answers_overlay]['puppet']['server'] == true, 'Standby compiler disabled')
check(standby_plan.operations.first[:apply_supported] == false, 'Standby apply presented as supported')
standby_init = Bootstrap::Plan.new(standby_cfg, 'ca-init').build
check(!standby_init.errors.empty? && standby_init.operations.empty?, 'Standby CA initialization was allowed')
begin
  Bootstrap.apply(standby_plan)
  raise 'Standby was applied before RDS/EFS and CA disablement implementation'
rescue RuntimeError => error
  check(error.message.start_with?('Standby --apply is not implemented'), 'Standby apply did not stop before mutation')
end
[nil, 'false', 'true', 0, 1].each do |invalid|
  invalid_role = Bootstrap::Plan.new(active_cfg.merge('ca_enabled' => invalid), 'openvox-config').build
  check(!invalid_role.errors.empty?, 'Non-Boolean CA role accepted')
end
bad_sans = Bootstrap::Plan.new(active_cfg.merge('server_certificate_sans' => ['bad;id']), 'ca-init').build
check(!bad_sans.errors.empty?, 'Invalid shared SAN accepted')

# Every public wrapper remains read-only unless --apply is supplied.
wrappers = Dir.glob(File.join(ROOT, '{server,agent}', '*.sh')).sort
check(wrappers.size == 7, 'Missing stage wrapper')
wrappers.each do |path|
  check(system('bash', '-n', path), "Bash syntax: #{path}")
  check(system('bash', path, '--help', out: File::NULL), "Help failed: #{path}")
end
%w[foreman-config openvox-config ca-init agent-config].each do |action|
  plan = shell_plan(action, fixture(agent: action.start_with?('agent-')))
  check(plan['mode'] == 'plan' && plan['unresolved'].empty?, "Invalid plan #{action}: #{plan['unresolved']}")
end

# Local repository plans never import keys or publish files. Invalid inputs block apply.
Dir.mktmpdir('repo-test-', File.join(ROOT, 'packages')) do |dir|
  repo = File.join(dir, 'rpms')
  FileUtils.mkdir_p(File.join(repo, 'repodata'))
  File.write(File.join(repo, 'repodata/repomd.xml'), 'plan fixture only')
  File.write(File.join(repo, 'example.rpm'), 'plan fixture only; not a real RPM')
  %w[foreman openvox].each { |name| File.write(File.join(dir, "#{name}.asc"), 'plan fixture only') }
  cfg = JSON.parse(File.read(File.join(FIXTURES, 'server-rocky9.json')))
  relative = dir.delete_prefix(ROOT + '/')
  cfg['repositories']['local_path'] = "#{relative}/rpms"
  cfg['repository_key_files'] = %w[foreman openvox].to_h { |name| [name, "#{relative}/#{name}.asc"] }
  cfg['repository_keys'] = { 'foreman' => 'A' * 40, 'openvox' => 'B' * 40 }
  run = lambda do |input_cfg, apply = false|
    input = File.join(dir, 'input.json'); File.write(input, JSON.generate(input_cfg))
    args = ['bash', File.join(ROOT, 'server/repo.sh'), '--config', input]
    args << '--apply' if apply
    Open3.capture3(*args)
  end
  out, err, status = run.call(cfg)
  check(status.success?, "Local repo plan failed: #{err}")
  plan = JSON.parse(out)
  check(plan['unresolved'].empty?, "Local repo unresolved: #{plan['unresolved']}")
  check(plan['operations'].map { |op| op['type'] } == %w[verify_and_import_key verify_and_import_key file], 'Unexpected operations')
  content = plan['operations'].last['content']
  check(content.include?("baseurl=file://#{repo}") && content.include?('gpgcheck=1'), 'Local path/signature protection missing')
  check(content.include?("gpgkey=file://#{dir}/foreman.asc"), 'Relative key path resolved incorrectly')
  check(Dir.children(repo).sort == %w[example.rpm repodata], 'Plan changed bundle')
  [['repositories', 'local_path', '../escape'], ['repositories', 'local_id', "bad\nrepo"],
   ['repositories', 'enabled_ids', ['unrelated']], ['repository_keys', 'foreman', 'bad'],
   ['repository_key_files', 'foreman', '/missing/key.asc'], ['os', 'architecture', 'aarch64']].each do |section, key, value|
    bad = Marshal.load(Marshal.dump(cfg)); bad[section][key] = value
    out, = run.call(bad)
    check(!JSON.parse(out)['unresolved'].empty?, "Unsafe input accepted: #{section}.#{key}")
    _, _, status = run.call(bad, true)
    check(!status.success?, 'Invalid apply was not blocked')
  end
  baseline = JSON.parse(File.read(File.join(ROOT, 'config/version.json'))).fetch('server')
  cfg['package_versions'].keys.each { |name| cfg['package_versions'][name] = fixture_version(baseline.fetch(name)) }
  # Copy only executable sources to exercise default config/server/server_active.json from another cwd.
  Dir.mktmpdir do |isolated|
    %w[server lib config].each { |name| FileUtils.cp_r(File.join(ROOT, name), isolated) }
    FileUtils.mkdir_p(File.join(isolated, 'config'))
    copy = Marshal.load(Marshal.dump(cfg))
    copy['repositories']['local_path'] = repo
    File.write(File.join(isolated, 'config/server/server_active.json'), JSON.generate(copy))
    %w[foreman-install openvox-install].each do |name|
      out, err, status = Open3.capture3('bash', File.join(isolated, "server/#{name}.sh"), chdir: '/')
      check(status.success?, "Default management input failed: #{err}")
      result = JSON.parse(out)
      check(result['unresolved'].empty?, "Management package plan unresolved: #{result['unresolved']}")
      args = result['operations'][0]['repository_args']
      check(args.include?("--setopt=foreman-import.baseurl=file://#{repo}") && args.include?('--disablerepo=*'), 'Local product repository not enforced')
      bad = Marshal.load(Marshal.dump(copy)); bad['repositories']['mode'] = 'managed'
      File.write(File.join(isolated, 'config/server/server_active.json'), JSON.generate(bad))
      out, = Open3.capture3('bash', File.join(isolated, "server/#{name}.sh"))
      check(!JSON.parse(out)['unresolved'].empty?, 'Management installer accepted external repository mode')
      File.write(File.join(isolated, 'config/server/server_active.json'), JSON.generate(copy))
    end
  end
  File.delete(File.join(repo, 'repodata/repomd.xml'))
  out, = run.call(cfg)
  check(!JSON.parse(out)['unresolved'].empty?, 'Missing metadata accepted')
end

# Rocky management stages use RPM names and approved existing repositories/local keys.
rocky = fixture
rocky['os'] = { 'id' => 'rocky', 'version' => '9', 'architecture' => 'x86_64' }
rocky['package_versions'].delete('ruby-foreman-puppet')
rocky['package_versions'].delete('postgresql-16')
rocky['package_versions'].merge!('rubygem-foreman_puppet' => '11.2.1-1.fm5_0.el9', 'postgresql-server' => '16.16-1.module+el9.9.0+40523+330be0f8')
rocky['repositories'] = { 'mode' => 'existing', 'enabled_ids' => %w[baseos appstream imported-products] }
rocky['repository_key_files'] = { 'foreman' => '/opt/import/foreman.asc', 'openvox' => '/opt/import/openvox.asc' }
%w[foreman-config openvox-config ca-init].each do |action|
  plan = Bootstrap::Plan.new(rocky, action).build
  check(plan.errors.empty?, "Rocky config rejected: #{action}: #{plan.errors}")
end
bad = Marshal.load(Marshal.dump(rocky)); bad['repositories']['enabled_ids'] = ['*']
check(!shell_plan('foreman-install', bad)['unresolved'].empty?, 'Wildcard repo allowlist accepted')
bad = Marshal.load(Marshal.dump(rocky)); bad['package_versions']['postgresql-server'] = '13.0-1.el9'
check(!shell_plan('foreman-install', bad)['unresolved'].empty?, 'Wrong PostgreSQL stream accepted')
arm_server = Marshal.load(Marshal.dump(rocky)); arm_server['os']['architecture'] = 'aarch64'
check(!shell_plan('foreman-install', arm_server)['unresolved'].empty?, 'ARM management server accepted')
check(!Bootstrap::Plan.new(arm_server, 'openvox-config').build.errors.empty?, 'ARM management config accepted')
legacy_rocky = Marshal.load(Marshal.dump(rocky)); legacy_rocky['os']['version'] = '8'
check(!shell_plan('foreman-install', legacy_rocky)['unresolved'].empty?, 'Rocky 8 management server accepted')

# Agent bundles are imported files; exercise both package families for every supported OS/CPU.
require 'digest'
Dir.mktmpdir do |dir|
  cfg = nil
  platforms = { 'ubuntu' => %w[22.04 24.04 26.04], 'rocky' => %w[8 9], 'amzn' => %w[2 2023] }
  platforms.each do |os, versions|
    versions.product(%w[x86_64 aarch64]).each do |version, arch|
      bundle = File.join(dir, "#{os}-#{version}-#{arch}"); FileUtils.mkdir_p(bundle)
      ext = os == 'ubuntu' ? 'deb' : 'rpm'
      name = "openvox-agent-fixture.#{ext}"; file = File.join(bundle, name)
      File.write(file, 'plan fixture only; never install')
      manifest = File.join(bundle, 'SHA256SUMS')
      File.write(manifest, "#{Digest::SHA256.file(file).hexdigest}  #{name}\n")
      cfg = fixture(agent: true); cfg['os'] = { 'id' => os, 'version' => version, 'architecture' => arch }
      expected = JSON.parse(File.read(File.join(ROOT, 'config/version.json'))).fetch('agent').fetch("#{os}-#{version}-#{arch}")
      cfg['package_versions']['openvox-agent'] = fixture_version(expected)
      cfg['packages'] = { 'path' => bundle, 'manifest_sha256' => Digest::SHA256.file(manifest).hexdigest }
      key = File.join(dir, 'openvox.asc'); File.write(key, 'plan fixture only')
      cfg['repository_key_files'] = { 'openvox' => key }
      plan = shell_plan('agent-install', cfg)
      check(plan['unresolved'].empty?, "Offline Agent plan errors: #{os}/#{version}/#{arch}: #{plan['unresolved']}")
      argv = plan['operations'].last['argv']
      check(argv.include?(file) && !argv.join.include?('https://'), 'Agent plan is not local')
      if os == 'ubuntu'
        check(argv.include?('--no-download') && argv.include?('Dir::Etc::sourcelist=/dev/null'), 'APT network not disabled')
      else
        check(argv.include?('--disablerepo=*') && argv.include?('--setopt=localpkg_gpgcheck=1'), 'RPM network/signature guard lost')
      end
      File.write(file, 'tampered')
      check(!shell_plan('agent-install', cfg)['unresolved'].empty?, 'Tampered Agent bundle accepted')
      File.write(file, 'plan fixture only; never install')
      cfg['package_versions']['openvox-agent'] = expected.start_with?('8') ? '9.4.0-1' : '8.33.0-1'
      check(!shell_plan('agent-install', cfg)['unresolved'].empty?, 'Wrong Agent series accepted')
    end
  end
  cfg['package_versions']['openvox-agent'] = '9.4.0-1'
  cfg['os'] = { 'id' => 'ubuntu', 'version' => '24.04', 'architecture' => 'x86_64' }
  bundle = File.join(dir, 'malicious'); FileUtils.mkdir_p(bundle)
  File.write(File.join(bundle, 'agent.deb'), 'fixture')
  manifest = File.join(bundle, 'SHA256SUMS')
  cfg['packages']['path'] = bundle
  ["#{'A' * 64}  ../outside.deb\n", "#{'A' * 64}  agent.deb\n#{'A' * 64}  agent.deb\n", "garbage\n"].each do |content|
    File.write(manifest, content); cfg['packages']['manifest_sha256'] = Digest::SHA256.file(manifest).hexdigest
    check(!shell_plan('agent-install', cfg)['unresolved'].empty?, 'Unsafe manifest accepted')
  end
  cfg['packages']['path'] = '../escape'
  check(!shell_plan('agent-install', cfg)['unresolved'].empty?, 'Bundle traversal accepted')
  input = File.join(dir, 'bad.json'); File.write(input, JSON.generate(cfg))
  _out, _err, status = Open3.capture3('bash', File.join(ROOT, 'agent/install.sh'), '--config', input, '--apply')
  check(!status.success?, 'Invalid offline apply accepted')
end

agent = Bootstrap::Plan.new(fixture(agent: true), 'agent-config').build
check(agent.errors.empty?, 'Valid Agent rejected')
check(agent.operations.map { |op| op[:type] } == %w[puppetconf bootstrap_instructions], 'Agent must not enroll/start or write policy Facts')
check(agent.operations.last[:automatic_execution] == false, 'Enrollment must be explicit')
check(!agent.operations.first[:content].include?('hostprivkey'), 'External PKI path retained')
%w[deploy_env team dr_site tls].each do |key|
  check(!Bootstrap::Plan.new(fixture(agent: true).merge(key => nil), 'agent-config').build.errors.empty?, "Legacy #{key} accepted")
end
check(!Bootstrap::Plan.new(fixture(agent: true).merge('puppet_ca_fingerprint' => nil), 'agent-config').build.errors.empty?, 'Missing CA anchor accepted')
check(!Bootstrap::Plan.new(fixture(agent: true).merge('puppet_environment' => 'sandbox'), 'agent-config').build.errors.empty?, 'Sandbox must remain TODO')

check(agent.operations.first[:content].include?('ca_port = 28140'), 'Agent CA port missing')
shared = fixture
%w[foreman_fqdn foreman_service_fqdn puppet_fqdn ca_fqdn].each { |key| shared[key] = 'foreman.zootopia.test.internal' }
shared['ca_port'] = 28140
shared_plan = Bootstrap::Plan.new(shared, 'openvox-config').build
check(shared_plan.errors.empty?, 'Shared DNS with distinct CA port rejected')
shared_overlay = shared_plan.operations.first[:answers_overlay]
check(shared_overlay['puppet']['ca_port'] == 28140, 'Server CA client port missing')
check(shared_overlay['foreman_proxy']['puppet_url'] == 'https://foreman.zootopia.test.internal:28140', 'Proxy CA API bypasses CA target group')
[0, 65536, '28140', "28140\n"].each do |value|
  check(!Bootstrap::Plan.new(shared.merge('ca_port' => value), 'openvox-config').build.errors.empty?, 'Invalid server CA port accepted')
  check(!Bootstrap::Plan.new(fixture(agent: true).merge('ca_port' => value), 'agent-config').build.errors.empty?, 'Invalid Agent CA port accepted')
end
server = Bootstrap::Plan.new(fixture, 'openvox-config').build
check(server.errors.empty?, server.errors.join('; '))
overlay = server.operations.first[:answers_overlay]
check(overlay['puppet']['server_ca'] == true && overlay['puppet']['autosign'] == false, 'CA/autosign policy')
check(overlay['foreman_proxy']['puppetca'] == true, 'CA Proxy disabled')
check(overlay['foreman_proxy']['puppet_ssl_cert'].include?('mgmt.dev.internal'), 'Proxy must use internal identity for Puppet API')
check(overlay['puppet']['server_foreman_ssl_ca'] == '/opt/pki/ca.pem', 'Internal service CA trust lost')
# Public UI/API uses ACM at the NLB. Certificate-authenticated service calls
# must bypass that listener or the original client certificate identity is lost.
check(overlay['foreman']['server_port'] == 80, 'Web offload requires backend HTTP 80')
check(overlay['foreman']['ssl'] == true && overlay['foreman']['server_ssl_port'] == 443, 'NLB backend must remain HTTPS')
check(overlay['foreman']['server_ssl_verify_client'] == 'optional', 'PAT/UI path must allow NLB without client cert')
check(overlay['foreman']['foreman_url'] == 'https://foreman.dev.internal', 'Public Foreman URL lost')
check(overlay['foreman']['serveraliases'].include?('mgmt.dev.internal') && overlay['foreman']['serveraliases'].include?('foreman-svc.dev.internal'), 'Internal vhost aliases missing')
check(overlay['puppet']['server_foreman_url'] == 'https://foreman-svc.dev.internal:7443', 'ENC/Facts/Reports must use TCP 7443')
check(overlay['foreman_proxy']['foreman_base_url'] == 'https://foreman-svc.dev.internal:7443', 'Proxy must use TCP 7443')
wrong_service_plan = Class.new(Bootstrap::Plan) do
  def server_answers(values)
    super.tap { |answers| answers['puppet']['server_foreman_url'] = 'https://' + values['foreman_fqdn'] }
  end
end
check(!wrong_service_plan.new(fixture, 'openvox-config').build.errors.empty?, 'Service mTLS accidentally routed through terminating NLB')
check(!Bootstrap::Plan.new(fixture.merge('foreman_service_fqdn' => nil), 'openvox-config').build.errors.empty?, 'Missing internal service DNS accepted')
check(!Bootstrap::Plan.new(fixture.reject { |key, _| key == 'foreman_service_fqdn' }, 'openvox-config').build.errors.empty?, 'Missing internal service DNS accepted')
check(!Bootstrap::Plan.new(fixture.reject { |key, _| key == 'foreman_service_fqdn' }, 'openvox-config').build.errors.empty?, 'Missing 7443 service DNS accepted')
missing_alias_plan = Class.new(Bootstrap::Plan) do
  def server_answers(values)
    super.tap { |answers| answers['foreman']['serveraliases'].delete(values['foreman_service_fqdn']) }
  end
end
check(!missing_alias_plan.new(fixture, 'openvox-config').build.errors.empty?, 'Missing service vhost alias accepted')
# The AWS YAML is a plan, not an AWS mutation. Keep its protocols consistent
# with client URLs: TLS web listener to HTTP backend, TCP service/compiler passthrough.
topology = Bootstrap.yaml(File.read(File.expand_path('../docs/architecture/dev-plan.yaml', __dir__)))
listeners = topology.fetch('load_balancer').fetch('listeners').to_h { |item| [item.fetch('port'), item] }
check(listeners.keys.sort == [443, 7443, 8140, 28140], 'Four-port NLB plan missing')
check(listeners[443].values_at('protocol', 'target_protocol', 'target_port') == ['TLS', 'TCP', 80], 'Web TLS offload plan mismatch')
check(listeners[7443].values_at('protocol', 'target_protocol', 'target_port', 'preserve_client_ip_enabled') == ['TCP', 'TCP', 443, false], '7443 passthrough/hairpin plan mismatch')
check(listeners[8140].values_at('protocol', 'target_protocol', 'target_port') == ['TCP', 'TCP', 8140], 'Agent passthrough plan mismatch')
check(listeners[28140].values_at('protocol', 'target_protocol', 'target_port', 'active_targets') == ['TCP', 'TCP', 8140, ['server1']], 'Single-active CA passthrough plan mismatch')
check(listeners[28140]['target_group'] != listeners[8140]['target_group'], 'CA routed into Compiler pool')
check(Bootstrap::Plan.new(fixture, 'foreman-config').build.operations == server.operations, 'Config aliases diverged')
check(!Bootstrap::Plan.new(fixture.merge('ca_mode' => 'external'), 'openvox-config').build.errors.empty?, 'Implicit PKI migration accepted')
init = Bootstrap::Plan.new(fixture, 'ca-init').build
check(init.errors.empty? && init.operations.first[:argv].include?('setup'), 'CA init plan missing')
check(init.operations.first[:argv].last.include?('ca.dev.internal'), 'CA SAN missing')

# Configuration is generated from JSON with no external .tmpl dependency.
check(Dir.glob(File.join(ROOT, 'config', '**', '*.tmpl')).empty?, 'Removed native templates reappeared')
agent_input = fixture(agent: true).merge('certname' => 'changed.dev.internal', 'puppet_environment' => 'production')
changed_agent = Bootstrap::Plan.new(agent_input, 'agent-config').build
check(changed_agent.errors.empty?, "JSON Agent input rejected: #{changed_agent.errors}")
changed_settings = Bootstrap.ini(changed_agent.operations.first[:content]).fetch('main')
check(changed_settings['certname'] == 'changed.dev.internal' && changed_settings['environment'] == 'production', 'JSON values did not reach Agent configuration')
check(changed_settings.values_at('runinterval', 'splay', 'splaylimit', 'use_cached_catalog', 'report', 'show_diff', 'http_connect_timeout', 'http_read_timeout') ==
      %w[30m true 30m false true false 30 120], 'Agent operational defaults changed')
check(changed_agent.operations.first[:source] == 'json' && server.operations.first[:sources] == ['json'], 'Configuration still depends on external templates')

# Default internal service TLS derives from the CA-issued node identity, without extra JSON paths.
builtin = fixture.reject { |key, _| key == 'tls' }
plan = Bootstrap::Plan.new(builtin, 'openvox-config').build
check(plan.errors.empty?, "Built-in TLS plan rejected: #{plan.errors}")
operation = plan.operations.first; tls = operation.fetch(:service_tls); answers = operation[:answers_overlay]
check(operation[:internal_tls], 'Built-in TLS staging missing')
check(tls['puppet_host_key'].end_with?('/private_keys/mgmt.dev.internal.pem'), 'Wrong CA-issued leaf key')
check(answers['foreman']['server_ssl_key'] == tls['host_key'], 'Foreman did not use its root-only leaf key copy')
check(answers['foreman_proxy']['ssl_key'] == tls['proxy_host_key'] && tls['proxy_host_key'] != tls['host_key'], 'Proxy lacks a separate permission-scoped copy')
check(answers['foreman_proxy']['puppet_ssl_key'] == tls['proxy_host_key'], 'Proxy CA API must use its readable leaf key copy')
check(answers['puppet']['server_foreman_ssl_key'] == tls['puppet_host_key'], 'Puppet must retain its original leaf key')
check(tls.values.none? { |path| path.end_with?('ca_key.pem') }, 'CA signing key exposed to a service')
init = Bootstrap::Plan.new(builtin, 'ca-init').build
sans = init.operations.first[:argv].last.split(',')
check(%w[mgmt.dev.internal foreman.dev.internal foreman-svc.dev.internal puppet.dev.internal ca.dev.internal].all? { |name| sans.include?(name) }, 'Foreman service SAN missing in CA-issued leaf')

custom = builtin.merge('service_tls_paths' => { 'foreman_directory' => '/srv/foreman-tls', 'proxy_directory' => '/srv/proxy-tls' })
custom_plan = Bootstrap::Plan.new(custom, 'openvox-config').build
check(custom_plan.errors.empty? && custom_plan.operations.first[:service_tls]['host_key'] == '/srv/foreman-tls/private/foreman-openvox.key', 'Custom service copy paths ignored')
%w[/../escape /etc/puppetlabs/puppet/ssl /etc/puppetlabs/puppetserver/ca /].each do |path|
  bad = builtin.merge('service_tls_paths' => { 'foreman_directory' => path })
  check(!Bootstrap::Plan.new(bad, 'openvox-config').build.errors.empty?, 'Unsafe service TLS directory accepted')
end
# Publish only leaf material into isolated directories; preserve source key and scope private-key access.
Dir.mktmpdir do |dir|
  File.chmod(0o750, dir)
  paths = tls.dup
  %w[puppet_ca_cert puppet_host_cert puppet_host_key].each do |key|
    paths[key] = File.join(dir, key); File.write(paths[key], "fixture-#{key}"); File.chmod(0o600, paths[key])
  end
  %w[ca_cert host_cert host_key proxy_ca_cert proxy_host_cert proxy_host_key].each { |key| paths[key] = File.join(dir, key) }
  labeler = File.join(dir, 'restorecon'); File.write(labeler, "#!/bin/sh\nexit 0\n"); File.chmod(0o700, labeler)
  Bootstrap.publish_service_tls(paths, owner_uid: Process.uid, owner_gid: Process.gid, proxy_gid: Process.gid, restorecon: labeler)
  check(File.read(paths['host_key']) == File.read(paths['puppet_host_key']), 'Leaf key not reused')
  check((File.stat(paths['host_key']).mode & 0o777) == 0o600, 'Foreman private key too broad')
  check((File.stat(paths['proxy_host_key']).mode & 0o777) == 0o640, 'Proxy private key mode incorrect')
  check((File.stat(paths['puppet_host_key']).mode & 0o777) == 0o600, 'Source key permissions changed')
  File.unlink(paths['proxy_host_key']); File.symlink(paths['puppet_host_key'], paths['proxy_host_key'])
  rejected = false
  begin Bootstrap.publish_service_tls(paths, owner_uid: Process.uid, owner_gid: Process.gid, proxy_gid: Process.gid, restorecon: labeler); rescue StandardError; rejected = true; end
  check(rejected, 'Service TLS symlink accepted')
end

existing = { 'foreman' => { 'db_password' => 'fixture-secret', 'db_manage' => false }, 'other' => true }
merged = Bootstrap.merge(existing, 'foreman' => { 'db_manage' => true })
check(merged['foreman']['db_password'] == 'fixture-secret' && existing['foreman']['db_manage'] == false, 'Merge lost secret or mutated input')
check(Bootstrap.merge_ini("[main]\nlogdest = syslog\n[agent]\nnoop = true\n", "[main]\nserver = new.internal\n").include?('noop = true'), 'Unmanaged Agent settings lost')
[-> { Bootstrap.yaml("puppet: true\npuppet: false\n") },
 -> { Bootstrap.merge_ini("[agent]\nserver = old.internal\n", "[main]\nserver = new.internal\n") }].each do |bad|
  raised = false; begin bad.call; rescue StandardError; raised = true; end
  check(raised, 'Ambiguous config accepted')
end
# Empty package-created directories permit initialization; partial state never does.
Dir.mktmpdir do |dir|
  ca = File.join(dir, 'ca')
  check(Bootstrap.ca_state(ca) == :empty, 'Absent CA state')
  FileUtils.mkdir_p(File.join(ca, 'signed'))
  check(Bootstrap.ca_state(ca) == :empty, 'Empty directory layout must not be treated as a CA')
  File.write(File.join(ca, 'ca_key.pem'), 'fixture, not a real key')
  check(Bootstrap.ca_state(ca) == :partial, 'Partial CA would be overwritten')
  %w[ca_crt.pem ca_crl.pem serial inventory.txt].each { |name| File.write(File.join(ca, name), 'fixture') }
  FileUtils.mkdir_p(File.join(ca, 'requests'))
  check(Bootstrap.ca_state(ca) == :existing, 'Existing CA must be preserved and verified')
end
# Existing Agent trust cannot silently move to a new CA.
Dir.mktmpdir do |dir|
  key = OpenSSL::PKey::RSA.new(1024)
  cert = OpenSSL::X509::Certificate.new
  cert.version = 2; cert.serial = 1
  cert.subject = OpenSSL::X509::Name.parse('/CN=fixture-ca')
  cert.issuer = cert.subject; cert.public_key = key.public_key
  cert.not_before = Time.now - 60; cert.not_after = Time.now + 3600
  cert.sign(key, OpenSSL::Digest::SHA256.new)
  file = File.join(dir, 'ca.pem'); File.write(file, cert.to_pem)
  fingerprint = OpenSSL::Digest::SHA256.hexdigest(cert.to_der).scan(/../).join(':')
  Bootstrap.verify_agent_anchor(file, fingerprint)
  # Key validation permits the explicitly approved service owner but never broad access.
  key_file = File.join(dir, 'key.pem'); File.write(key_file, key.to_pem); File.chmod(0o640, key_file)
  Bootstrap.verify_pair(file, key_file, file, [], owners: [Process.uid])
  [0o660, 0o644].each do |mode|
    File.chmod(mode, key_file)
    rejected_key = false
    begin Bootstrap.verify_pair(file, key_file, file, [], owners: [Process.uid]); rescue StandardError; rejected_key = true; end
    check(rejected_key, 'Unsafe key permissions accepted')
  end
  File.chmod(0o600, key_file)
  rejected_owner = false
  begin Bootstrap.verify_pair(file, key_file, file, [], owners: []); rescue StandardError; rejected_owner = true; end
  check(rejected_owner, 'Unapproved key owner accepted')

  rejected = false
  begin Bootstrap.verify_agent_anchor(file, (['00'] * 32).join(':')); rescue StandardError; rejected = true; end
  check(rejected, 'Existing CA silently replaced')
end
# An invalid plan cannot issue commands or touch /etc.
invalid = Bootstrap::Plan.new(JSON.parse(File.read(File.join(FIXTURES, 'server-rocky9.json'))), 'openvox-config').build
raised = false; begin Bootstrap.apply(invalid); rescue StandardError; raised = true; end
check(raised, 'Missing input did not block apply')
# Timeout kills child processes before Open3 waits for them.
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
raised = false; begin Bootstrap.run([RbConfig.ruby, '-e', 'sleep 20'], seconds: 0.1); rescue StandardError; raised = true; end
check(raised && Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 5, 'Timeout did not bound process lifetime')
# Stub only the local DNS/interface view; other read-only OS/resource checks
# may fail on this test machine. Assert DNS roles without pretending to run AWS.
Dir.mktmpdir do |dir|
  stubs = {
    'hostname' => "echo mgmt.dev.internal\n",
    'ip' => "echo '2: eth0 inet 10.1.0.10/24'\n",
    'getent' => <<~SH,
      case "$2" in
        foreman.dev.internal|puppet.dev.internal|foreman-svc.dev.internal) echo "${TEST_SERVICE_IP:-10.1.0.99} STREAM $2" ;;
        ca.dev.internal) echo "${TEST_CA_IP:-10.1.0.99} STREAM $2" ;;
        *) echo "10.1.0.10 STREAM $2" ;;
      esac
    SH
  }
  stubs.each { |name, code| path = File.join(dir, name); File.write(path, "#!/bin/bash\n" + code); File.chmod(0o700, path) }
  script = File.expand_path('../scripts/server-preflight.sh', __dir__)
  args = %w[mgmt.dev.internal foreman.dev.internal puppet.dev.internal ca.dev.internal foreman-svc.dev.internal]
  env = { 'PATH' => dir + ':' + ENV.fetch('PATH') }
  out, = Open3.capture3(env, 'bash', script, *args)
  check(out.include?('PASS Host DNS reaches this VM: mgmt.dev.internal') &&
        out.include?('PASS Service DNS resolves off-VM; confirm NLB alias separately: ca.dev.internal') &&
        out.include?('PASS Service DNS resolves off-VM; confirm NLB alias separately: foreman.dev.internal') &&
        out.include?('PASS Service DNS resolves off-VM; confirm NLB alias separately: foreman-svc.dev.internal'), 'NLB DNS roles rejected')
  out, = Open3.capture3(env.merge('TEST_SERVICE_IP' => '10.1.0.10'), 'bash', script, *args)
  check(out.include?('FAIL Service DNS bypasses NLB'), 'Direct service DNS accepted as NLB')
  out, = Open3.capture3(env.merge('TEST_CA_IP' => '10.1.0.10'), 'bash', script, *args)
  check(out.include?('FAIL Service DNS bypasses NLB'), 'CA DNS bypasses selected CA listener')
end
puts 'Passed: 7 wrappers; all stages plan-only; 7 OS x 2 architectures; exact pins; internal CA/manual approval/trust anchor; JSON-generated native settings; merge/guards; timeout; NLB/backend TLS and DNS roles.'
