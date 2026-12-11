#!/usr/bin/env bash
# Repository/package stages need Bash+jq only. Configuration uses OpenVox's Ruby.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
action=${1:-}; shift || true
usage() {
  if [[ $action == agent-* ]]; then
    echo "Usage: $action --config INPUT.json [--apply] (default: read-only plan)"
  else
    echo "Usage: $action [--config INPUT.json] [--apply] (default: read-only plan, bootstrap/config/server.json)"
  fi
}
input=; apply=false; local_packages=false
while (($#)); do
  case $1 in
    --help|-h) usage; exit 0;;
    --config) [[ $# -ge 2 ]] || { usage >&2; exit 1; }; input=$2; shift 2;;
    --apply) apply=true; shift;;
    --local-packages) local_packages=true; shift;;
    *) echo "Unknown argument: $1" >&2; exit 1;;
  esac
done
[[ -n $input || $action == agent-* ]] || input=$root/config/server.json
[[ -n $input && -f $input ]] || { usage >&2; exit 1; }
case $action in
  *-config|ca-init)
    ruby_bin=${FOREMAN_BOOTSTRAP_RUBY:-/opt/puppetlabs/puppet/bin/ruby}
    if [[ ! -x $ruby_bin ]]; then ruby_bin=$(command -v ruby || true); fi
    [[ -n $ruby_bin && -x $ruby_bin ]] || { echo 'Install OpenVox Agent first (Ruby runtime); no Python required' >&2; exit 1; }
    args=("$root/lib/configure.rb" "$action" --config "$input")
    if $apply; then args+=(--apply); fi
    exec "$ruby_bin" "${args[@]}";;
  foreman-repo|openvox-repo|agent-repo|foreman-install|openvox-install|agent-install) ;;
  *) echo 'Unknown stage' >&2; exit 1;;
esac
command -v jq >/dev/null || { echo 'jq is required for repository/package stages' >&2; exit 1; }
jq -e 'type=="object"' "$input" >/dev/null
get() { jq -r "$1 // empty" "$input"; }
os_id=$(get .os.id); os_version=$(get .os.version); arch=$(get .os.architecture)
errors=(); operations='[]'
error() { errors+=("$1"); }
add() { operations=$(jq -c --argjson item "$1" '. + [$item]' <<<"$operations"); }
case "$os_id/$os_version" in ubuntu/22.04|ubuntu/24.04|ubuntu/26.04|rocky/8|rocky/9|amzn/2|amzn/2023) ;; *) error 'Unsupported OS/version';; esac
[[ $arch == x86_64 || $arch == aarch64 ]] || error 'Architecture must be x86_64 or aarch64'
if [[ $action != agent-* && $os_id/$os_version/$arch != ubuntu/24.04/x86_64 && $os_id/$os_version/$arch != rocky/9/x86_64 ]]; then error 'Management server requires Rocky 9 x86_64 or legacy Ubuntu 24.04 x86_64'; fi
repo_mode=$(get .repositories.mode); repo_mode=${repo_mode:-managed}
[[ $repo_mode == managed || $repo_mode == existing ]] || error 'repositories.mode must be managed or existing'
repo_args=()
if [[ $repo_mode == existing ]]; then
  [[ $os_id != ubuntu ]] || error 'Existing repository mode currently requires RPM'
  mapfile -t repo_ids < <(jq -r '.repositories.enabled_ids // [] | .[]' "$input")
  ((${#repo_ids[@]})) || error 'Set repositories.enabled_ids for approved OS and imported RPM repos'
  repo_args+=('--disablerepo=*')
  for repo_id in "${repo_ids[@]}"; do
    [[ $repo_id =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || { error 'Invalid repository ID'; continue; }
    repo_args+=("--enablerepo=$repo_id" "--setopt=$repo_id.gpgcheck=1")
  done
fi
# Public management installers consume imported RPMs; legacy/Agent internals remain separate.
if $local_packages; then
  [[ $action == foreman-install || $action == openvox-install ]] || error 'Local package mode is only for management package installation'
  [[ $os_id/$os_version/$arch == rocky/9/x86_64 ]] || error 'Imported management RPMs require Rocky 9 x86_64'
  [[ $repo_mode == existing ]] || error 'Management installation requires repositories.mode=existing; prepare server/repo.sh first'
  local_id=$(get .repositories.local_id); local_id=${local_id:-foreman-import}
  [[ $local_id =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || error 'Invalid local repository ID'
  jq -e --arg id "$local_id" '(.repositories.enabled_ids // []) | index($id) != null' "$input" >/dev/null || error 'Include local_id in repositories.enabled_ids'
  local_path=$(get .repositories.local_path)
  [[ -n $local_path ]] || error 'Set repositories.local_path'
  [[ $local_path == /* ]] || local_path=$root/$local_path
  if [[ $local_path =~ ^/[A-Za-z0-9_./-]+$ && /$local_path/ != */../* && /$local_path/ != */./* ]]; then
    [[ -f $local_path/repodata/repomd.xml && ! -L $local_path ]] || error 'Prepare the imported RPM repository metadata first'
    # Override product repo URLs even if an older external definition has the same ID.
    repo_args+=("--setopt=$local_id.baseurl=file://$local_path" "--setopt=$local_id.mirrorlist=" "--setopt=$local_id.metalink=")
  else
    error 'Invalid repositories.local_path'
  fi
fi
if [[ $action == *-repo ]]; then
  product=openvox; [[ $action != foreman-repo ]] || product=foreman
  fingerprint=$(get ".repository_keys.$product")
  [[ $fingerprint =~ ^[A-F0-9]{40}$ ]] || error "Set valid repository_keys.$product primary fingerprint"
  series=9; [[ $os_id/$os_version != amzn/2 ]] || series=8
  key_path=/usr/share/keyrings/$product-bootstrap.gpg
  key_file=$(get ".repository_key_files.$product")
  [[ -z $key_file || $key_file =~ ^/[A-Za-z0-9_./-]+$ ]] || error 'Key file must be an absolute path'
  key_url=https://apt.voxpupuli.org/GPG-KEY-openvox.pub
  [[ $product != foreman ]] || key_url=https://deb.theforeman.org/foreman.asc
  family=el; [[ $os_id != amzn ]] || family=amazon
  if [[ $os_id == ubuntu ]]; then
    source=config/repos/apt/$product.sources.tmpl
    destination=/etc/apt/sources.list.d/$product-bootstrap.sources
    rpm=false
  else
    source=config/repos/yum/$product.repo.tmpl
    destination=/etc/yum.repos.d/$product-bootstrap.repo
    key_url=https://yum.voxpupuli.org/GPG-KEY-openvox.pub
    if [[ $product == foreman ]]; then
      key_url=$(get .repositories.foreman.key_url)
      [[ -n $key_file || $key_url =~ ^https://[^[:space:]]+$ ]] || error 'Set Foreman RPM key_url or local repository_key_files.foreman'
    fi
    rpm=true
  fi
  content=$(cat "$root/$source")
  if [[ $rpm == true && $product == foreman ]]; then
    baseurl=$(get .repositories.foreman.baseurl)
    plugins_baseurl=$(get .repositories.foreman.plugins_baseurl)
    if [[ $repo_mode == managed ]]; then
      for url in "$baseurl" "$plugins_baseurl"; do
        [[ $url =~ ^https://[^[:space:]]+$ || $url =~ ^file:///[A-Za-z0-9_./-]+$ ]] || error 'Set approved Foreman and plugin RPM baseurls (https:// or file:///)'
      done
    fi
    content=${content//\{\{baseurl\}\}/$baseurl}
    content=${content//\{\{plugins_baseurl\}\}/$plugins_baseurl}
  fi
  if [[ $repo_mode == existing && -z $key_file ]]; then error "Existing repos require local repository_key_files.$product"; fi
  content=${content//\{\{key_path\}\}/$key_path}
  content=${content//\{\{series\}\}/$series}
  content=${content//\{\{os_version\}\}/$os_version}
  content=${content//\{\{rpm_family\}\}/$family}
  [[ $content != *'{{'* && $content != *'}}'* ]] || error 'Unknown repository template variable'
  add "$(jq -nc --arg local_file "$key_file" --arg url "$key_url" --arg fingerprint "$fingerprint" --arg path "$key_path" --argjson rpm "$rpm" '{type:"key",local_file:$local_file,url:$url,fingerprint:$fingerprint,path:$path,rpm:$rpm}')"
  if [[ $repo_mode == managed ]]; then
  add "$(jq -nc --arg path "$destination" --arg content "$content" --arg source "$source" '{type:"file",path:$path,content:($content+"\n"),source:$source,mode:420}')"
  fi
  if [[ $os_id == ubuntu ]]; then add '{"type":"command","argv":["apt-get","update"]}'; fi
else
  case $action in foreman-install) package_file=foreman.json;; openvox-install) package_file=openvox-server.json;; agent-install) package_file=openvox-agent.json;; esac
  [[ $action != foreman-install || $os_id != rocky ]] || package_file=foreman-rpm.json
  pins='{}'
  mapfile -t packages < <(jq -er '.[]' "$root/config/packages/$package_file")
  ((${#packages[@]})) || error 'Package list is empty'
  for package in "${packages[@]}"; do
    [[ $package =~ ^[a-z0-9][a-z0-9+._-]*$ ]] || { error 'Invalid package list'; continue; }
    pin=$(get ".package_versions[\"$package\"]")
    [[ $pin =~ ^[A-Za-z0-9.+:~_-]+$ ]] || error "Set valid package_versions.$package"
    baseline_key=$package
    [[ $package != rubygem-foreman_puppet ]] || baseline_key=foreman-puppet-plugin
    [[ $package != postgresql-server ]] || { [[ $pin == 16.* ]] || error 'PostgreSQL 16 stream is required; select/verify it before install'; }
    if [[ $package == openvox-agent && $os_id/$os_version == amzn/2 ]]; then baseline_key=amazon2-agent; fi
    baseline=$(jq -r --arg key "$baseline_key" '.[$key] // empty' "$root/config/versions.json")
    if [[ -n $baseline && $pin != "$baseline" && $pin != "$baseline-"* ]]; then error "Pin $package to upstream $baseline plus distribution revision"; fi
    pins=$(jq -c --arg key "$package" --arg value "$pin" '. + {($key):$value}' <<<"$pins")
  done
  add "$(jq -nc --arg os "$os_id" --arg version "$os_version" --argjson pins "$pins" --argjson repository_args "$(printf '%s\n' "${repo_args[@]}" | jq -Rsc 'split("\n") | map(select(length>0))')" '{type:"packages",os:$os,version:$version,pins:$pins,repository_args:$repository_args}')"
fi
unresolved='[]'
for issue in "${errors[@]}"; do unresolved=$(jq -c --arg issue "$issue" '. + [$issue]' <<<"$unresolved"); done
if ! $apply; then jq -n --arg action "$action" --argjson unresolved "$unresolved" --argjson operations "$operations" '{action:$action,mode:"plan",unresolved:$unresolved,operations:$operations}'; exit 0; fi
((${#errors[@]}==0)) || { printf '%s\n' "${errors[@]}" >&2; exit 1; }
[[ $EUID == 0 ]] || { echo '--apply must run as root on the target' >&2; exit 1; }
# Read os-release as data, never source an input file as shell code.
actual_id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')
actual_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '"')
[[ $os_id != rocky ]] || actual_version=${actual_version%%.*}
[[ $actual_id/$actual_version/$(uname -m) == "$os_id/$os_version/$arch" ]] || { echo 'Target OS does not match input' >&2; exit 1; }
exec 9>/run/lock/foreman-openvox-bootstrap.lock
flock -n 9 || { echo 'Another bootstrap is running' >&2; exit 1; }
tmp=$(mktemp -d); policy_owned=false
cleanup() { if $policy_owned; then rm -f /usr/sbin/policy-rc.d; fi; rm -rf -- "$tmp"; }
trap cleanup EXIT
atomic() {
  local target=$1 source_file=$2
  [[ ! -L $target ]] || { echo "Refusing symlink: $target" >&2; exit 1; }
  install -d -m 0755 "$(dirname -- "$target")"
  local staged; staged=$(mktemp "$(dirname -- "$target")/.bootstrap-XXXXXX")
  install -m 0644 -- "$source_file" "$staged"; mv -f -- "$staged" "$target"
}
if [[ $action == *-repo ]]; then
  if [[ $os_id == ubuntu ]]; then
    legacy=${destination%.sources}.list
    [[ ! -e $legacy && ! -L $legacy ]] || { echo "Review legacy repository first: $legacy" >&2; exit 1; }
  fi
  if [[ -n $key_file ]]; then
    [[ -f $key_file && ! -L $key_file ]] || { echo 'Local GPG key file missing or symlink' >&2; exit 1; }
    cp -- "$key_file" "$tmp/key.asc"
  else
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 30 --max-filesize 1048576 "$key_url" -o "$tmp/key.asc"
  fi
  install -d -m 0700 "$tmp/gnupg"
  GNUPGHOME=$tmp/gnupg gpg --batch --show-keys --with-colons "$tmp/key.asc" > "$tmp/key-info"
  actual=$(awk -F: '$1=="pub"{primary=1;next} $1=="sub"{primary=0} $1=="fpr"&&primary{print $10;primary=0}' "$tmp/key-info")
  [[ $actual == "$fingerprint" ]] || { echo 'Primary key fingerprint mismatch' >&2; exit 1; }
  if $rpm; then
    atomic "$key_path.asc" "$tmp/key.asc"; timeout 120 rpm --import "$key_path.asc"
  else
    GNUPGHOME=$tmp/gnupg gpg --batch --dearmor --output "$tmp/key.gpg" "$tmp/key.asc"
    atomic "$key_path" "$tmp/key.gpg"
  fi
  if [[ $repo_mode == managed ]]; then
    printf '%s\n' "$content" > "$tmp/repository"; atomic "$destination" "$tmp/repository"
  fi
  if [[ $os_id == ubuntu ]]; then timeout 600 apt-get update; fi
else
  for legacy in puppet-agent puppetserver puppet-enterprise; do
    if [[ $os_id == ubuntu ]]; then
      status=$(dpkg-query -W '-f=${db:Status-Status}' "$legacy" 2>/dev/null || true)
      [[ $status != installed ]] || { echo "Explicit migration required for $legacy" >&2; exit 1; }
    elif rpm -q "$legacy" >/dev/null 2>&1; then echo "Explicit migration required for $legacy" >&2; exit 1; fi
  done
  args=()
  for package in "${packages[@]}"; do
    pin=$(jq -r --arg key "$package" '.[$key]' <<<"$pins")
    if [[ $os_id == ubuntu ]]; then args+=("$package=$pin"); else args+=("$package-$pin"); fi
  done
  if [[ $os_id == ubuntu ]]; then
    if [[ ! -e /usr/sbin/policy-rc.d && ! -L /usr/sbin/policy-rc.d ]]; then
      printf '#!/bin/sh\nexit 101\n' > "$tmp/policy"; install -m 0755 "$tmp/policy" /usr/sbin/policy-rc.d; policy_owned=true
    fi
    timeout 600 apt-get update
    DEBIAN_FRONTEND=noninteractive timeout 3600 apt-get install -y --no-remove "${args[@]}"
  else
    manager=dnf; [[ $os_id/$os_version != amzn/2 ]] || manager=yum
    timeout 3600 "$manager" "${repo_args[@]}" --setopt=gpgcheck=1 install -y "${args[@]}"
  fi
  for package in "${packages[@]}"; do
    expected=$(jq -r --arg key "$package" '.[$key]' <<<"$pins")
    if [[ $os_id == ubuntu ]]; then actual=$(dpkg-query -W '-f=${Version}' "$package"); else actual=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$package"); fi
    [[ $actual == "$expected" ]] || { echo "Installed version differs: $package" >&2; exit 1; }
  done
fi
