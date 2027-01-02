#!/usr/bin/env bash
# Repository/package stages need Bash+jq only. Configuration uses OpenVox's Ruby.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
action=${1:-}; shift || true
# Agent installation consumes imported packages without any external repository.
case $action in agent-install) exec bash "$root/lib/agent-install.sh" "$@";; esac
usage() {
  if [[ $action == agent-* ]]; then
    echo "Usage: $action --config bootstrap/config/agent/PLATFORM.json [--apply] (default: read-only plan; explicit Agent input required)"
  else
    echo "Usage: $action [--config INPUT.json] [--apply] (default: read-only plan, bootstrap/config/server/server_active.json)"
  fi
}
input=; apply=false
while (($#)); do
  case $1 in
    --help|-h) usage; exit 0;;
    --config) [[ $# -ge 2 ]] || { usage >&2; exit 1; }; input=$2; shift 2;;
    --apply) apply=true; shift;;
    *) echo "Unknown argument: $1" >&2; exit 1;;
  esac
done
if [[ -z $input ]]; then
  if [[ $action == agent-config ]]; then
    echo 'Select an Agent platform with --config bootstrap/config/agent/PLATFORM.json' >&2
    exit 2
  fi
  input=$root/config/server/server_active.json
fi
[[ -n $input && -f $input ]] || { usage >&2; exit 1; }
case $action in
  *-config|ca-init)
    ruby_bin=${FOREMAN_BOOTSTRAP_RUBY:-/opt/puppetlabs/puppet/bin/ruby}
    if [[ ! -x $ruby_bin ]]; then ruby_bin=$(command -v ruby || true); fi
    [[ -n $ruby_bin && -x $ruby_bin ]] || { echo 'Install OpenVox Agent first (Ruby runtime); no Python required' >&2; exit 1; }
    args=("$root/lib/configure.rb" "$action" --config "$input")
    if $apply; then args+=(--apply); fi
    exec "$ruby_bin" "${args[@]}";;
  foreman-install|openvox-install) ;;
  *) echo 'Unknown stage' >&2; exit 1;;
esac
command -v jq >/dev/null || { echo 'jq is required for repository/package stages' >&2; exit 1; }
jq -e 'type=="object"' "$input" >/dev/null
source "$root/lib/package-version.sh"
version_file=$root/config/version.json
jq -e '.server | type == "object"' "$version_file" >/dev/null
get() { jq -r "$1 // empty" "$input"; }
os_id=$(get .os.id); os_version=$(get .os.version); arch=$(get .os.architecture)
errors=(); operations='[]'
error() { errors+=("$1"); }
add() { operations=$(jq -c --argjson item "$1" '. + [$item]' <<<"$operations"); }
[[ $arch == x86_64 || $arch == aarch64 ]] || error 'Architecture must be x86_64 or aarch64'
[[ $os_id/$os_version/$arch == rocky/9/x86_64 ]] || error 'Management package installation requires Rocky 9 x86_64'
repo_mode=$(get .repositories.mode)
[[ $repo_mode == existing ]] || error 'Use repositories.mode=existing for imported RPMs'
repo_args=()
if [[ $repo_mode == existing ]]; then
  mapfile -t repo_ids < <(jq -r '.repositories.enabled_ids // [] | .[]' "$input")
  ((${#repo_ids[@]})) || error 'Set repositories.enabled_ids for approved OS and imported RPM repos'
  repo_args+=('--disablerepo=*')
  for repo_id in "${repo_ids[@]}"; do
    [[ $repo_id =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || { error 'Invalid repository ID'; continue; }
    repo_args+=("--enablerepo=$repo_id" "--setopt=$repo_id.gpgcheck=1")
  done
fi
# Management installation always consumes imported RPMs.
if [[ $action == foreman-install || $action == openvox-install ]]; then
  [[ $repo_mode == existing ]] || error 'Management installation requires repositories.mode=existing; prepare server/repo.sh first'
  local_id=$(get .repositories.local_id); local_id=${local_id:-foreman-import}
  [[ $local_id =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || error 'Invalid local repository ID'
  jq -e --arg id "$local_id" '(.repositories.enabled_ids // []) | index($id) != null' "$input" >/dev/null || error 'Include local_id in repositories.enabled_ids'
  local_path=$(get .repositories.local_path); local_path=${local_path:-packages/rpm}
  [[ $local_path == /* ]] || local_path=$root/$local_path
  if [[ $local_path =~ ^/[A-Za-z0-9_./-]+$ && /$local_path/ != */../* && /$local_path/ != */./* ]]; then
    [[ -f $local_path/repodata/repomd.xml && ! -L $local_path ]] || error 'Prepare the imported RPM repository metadata first'
    # Override product repo URLs even if an older external definition has the same ID.
    repo_args+=("--setopt=$local_id.baseurl=file://$local_path" "--setopt=$local_id.mirrorlist=" "--setopt=$local_id.metalink=")
  else
    error 'Invalid repositories.local_path'
  fi
fi
case $action in foreman-install) package_file=foreman.json;; openvox-install) package_file=openvox-server.json;; esac
  pins='{}'
  mapfile -t packages < <(jq -er '.[]' "$root/config/server/package-lists/$package_file")
  ((${#packages[@]})) || error 'Package list is empty'
  for package in "${packages[@]}"; do
    [[ $package =~ ^[a-z0-9][a-z0-9+._-]*$ ]] || { error 'Invalid package list'; continue; }
    policy=$(jq -r --arg key "$package" '.server[$key] // empty' "$version_file")
    version_policy_valid "$policy" || error "Set server.$package in config/version.json"
    requested=$(get ".package_versions[\"$package\"]")
    if [[ -n $requested ]]; then
      version_matches "$policy" "$requested" || error "Legacy package_versions.$package conflicts with config/version.json"
      policy=$requested
    fi
    pin=''
    if ! pin=$(version_resolve "$policy" "$package" "$local_path" rpm); then error "Cannot resolve $package from config/version.json and approved RPMs"; fi
    [[ $package != postgresql-server ]] || { [[ $pin == 16.* ]] || error 'PostgreSQL 16 stream is required; select/verify it before install'; }
    pins=$(jq -c --arg key "$package" --arg value "$pin" '. + {($key):$value}' <<<"$pins")
  done
  add "$(jq -nc --arg os "$os_id" --arg version "$os_version" --argjson pins "$pins" --argjson repository_args "$(printf '%s\n' "${repo_args[@]}" | jq -Rsc 'split("\n") | map(select(length>0))')" '{type:"packages",os:$os,version:$version,pins:$pins,repository_args:$repository_args}')"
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
for legacy in puppet-agent puppetserver puppet-enterprise; do
  if rpm -q "$legacy" >/dev/null 2>&1; then echo "Explicit migration required for $legacy" >&2; exit 1; fi
done
args=()
for package in "${packages[@]}"; do
  pin=$(jq -r --arg key "$package" '.[$key]' <<<"$pins")
  args+=("$package-$pin")
done
timeout 3600 dnf "${repo_args[@]}" --setopt=gpgcheck=1 install -y "${args[@]}"
for package in "${packages[@]}"; do
  expected=$(jq -r --arg key "$package" '.[$key]' <<<"$pins")
  actual=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$package")
  [[ $actual == "$expected" ]] || { echo "Installed version differs: $package" >&2; exit 1; }
done
