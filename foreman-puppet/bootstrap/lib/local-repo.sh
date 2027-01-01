#!/usr/bin/env bash
# Prepare a file:// repository from imported RPMs. Never downloads or installs packages.
set -euo pipefail
export LC_ALL=C
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
input=$root/config/server/server_active.json
apply=false
usage() { echo 'Usage: server/repo.sh [--config INPUT.json] [--apply] (default: plan, config/server/server_active.json)'; }
while (($#)); do
  case $1 in
    --help|-h) usage; exit 0;;
    --config) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; input=$2; shift 2;;
    --apply) apply=true; shift;;
    *) usage >&2; exit 2;;
  esac
done
command -v jq >/dev/null || { echo 'jq is required' >&2; exit 1; }
[[ -f $input ]] || { echo "Prepare $root/config/server/server_active.json and fill it first" >&2; exit 1; }
jq -e 'type == "object"' "$input" >/dev/null
get() { jq -r "$1 // empty" "$input"; }
errors=(); operations='[]'
error() { errors+=("$1"); }
add() { operations=$(jq -c --argjson op "$1" '. + [$op]' <<<"$operations"); }
path() {
  local value=$1
  [[ $value == /* ]] || value=$root/$value
  # Paths go into INI file URLs. Reject whitespace, traversal and option-like input.
  [[ $value =~ ^/[A-Za-z0-9_./-]+$ && /$value/ != */../* && /$value/ != */./* ]] || return 1
  printf '%s' "$value"
}
[[ $(get .os.id)/$(get .os.version)/$(get .os.architecture) == rocky/9/x86_64 ]] || error 'Local management repository requires Rocky 9 x86_64'
[[ $(get .repositories.mode) == existing ]] || error 'Use repositories.mode=existing for local RPM preparation'
repo_id=$(get .repositories.local_id); repo_id=${repo_id:-foreman-import}
[[ $repo_id =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || error 'Invalid local repository ID'
jq -e --arg id "$repo_id" '(.repositories.enabled_ids | type == "array") and (.repositories.enabled_ids | index($id) != null)' "$input" >/dev/null || error 'Include local_id in repositories.enabled_ids'
# Fixed artifact directory; keep explicit legacy paths for existing private inputs.
repo_path=$(get .repositories.local_path); repo_path=${repo_path:-packages/rpm}
repo_dir=$(path "$repo_path") || { error 'Invalid repositories.local_path'; repo_dir=''; }
[[ -f $repo_dir/repodata/repomd.xml && ! -L $repo_dir ]] || error 'Prepare packages/rpm/repodata first; use createrepo_c for a non-module bundle or preserve original module metadata'
shopt -s nullglob
rpms=("$repo_dir"/*.rpm)
((${#rpms[@]})) || error 'No RPMs found in the local repository root'
key_files=(); fingerprints=()
for product in foreman openvox; do
  value=$(get ".repository_key_files.$product"); value=${value:-config/keys/$product.pub}
  file=$(path "$value") || { error "Invalid repository_key_files.$product"; file=''; }
  [[ -n $value && -f $file && ! -L $file ]] || error "Prepare public key: $file"
  fingerprint=$(get ".repository_keys.$product")
  approval=$root/config/keys/$product.fingerprint
  if [[ -z $fingerprint && -f $approval && ! -L $approval ]]; then fingerprint=$(<"$approval"); fi
  [[ $fingerprint =~ ^[A-F0-9]{40}$ ]] || error "Set approved primary fingerprint in $approval"
  key_files+=("$file"); fingerprints+=("$fingerprint")
  add "$(jq -nc --arg path "$file" --arg fingerprint "$fingerprint" '{type:"verify_and_import_key",path:$path,fingerprint:$fingerprint}')"
done
content=$(printf '[%s]\nname=Approved imported management packages\nbaseurl=file://%s\nenabled=1\ngpgcheck=1\ngpgkey=file://%s\n       file://%s\n' "$repo_id" "$repo_dir" "${key_files[0]}" "${key_files[1]}")
destination=/etc/yum.repos.d/$repo_id.repo
add "$(jq -nc --arg path "$destination" --arg content "$content" '{type:"file",path:$path,content:($content+"\n")}')"
unresolved='[]'
for issue in "${errors[@]}"; do unresolved=$(jq -c --arg issue "$issue" '. + [$issue]' <<<"$unresolved"); done
if ! $apply; then
  jq -n --argjson unresolved "$unresolved" --argjson operations "$operations" '{action:"local-repo",mode:"plan",unresolved:$unresolved,operations:$operations}'
  exit 0
fi
((${#errors[@]}==0)) || { printf '%s\n' "${errors[@]}" >&2; exit 1; }
[[ $EUID == 0 ]] || { echo '--apply must run as root on the target' >&2; exit 1; }
actual_id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')
actual_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '"')
[[ $actual_id/${actual_version%%.*}/$(uname -m) == rocky/9/x86_64 ]] || { echo 'Target OS does not match Rocky 9 x86_64' >&2; exit 1; }
for command in gpg rpm rpmkeys timeout flock; do command -v "$command" >/dev/null || { echo "Missing tool: $command" >&2; exit 1; }; done
[[ ! -L $destination ]] || { echo 'Refusing symlink repository file' >&2; exit 1; }
exec 9>/run/lock/foreman-openvox-bootstrap.lock
flock -n 9 || { echo 'Another bootstrap is running' >&2; exit 1; }
tmp=$(mktemp -d); staged=''
trap 'rm -rf -- "$tmp"; [[ -z $staged ]] || rm -f -- "$staged"' EXIT
install -d -m 0700 "$tmp/gnupg"
# Verify every key before changing the RPM trust store.
for i in "${!key_files[@]}"; do
  GNUPGHOME=$tmp/gnupg gpg --batch --show-keys --with-colons "${key_files[$i]}" > "$tmp/key-info"
  actual=$(awk -F: '$1=="pub"{primary=1;next} $1=="sub"{primary=0} $1=="fpr"&&primary{print $10;primary=0}' "$tmp/key-info")
  [[ $actual == "${fingerprints[$i]}" ]] || { echo 'Primary key fingerprint mismatch' >&2; exit 1; }
done
for file in "${key_files[@]}"; do timeout 120 rpm --import "$file"; done
# Refuse unsigned/wrong-architecture RPMs before publishing the repo definition.
for file in "${rpms[@]}"; do
  [[ ! -L $file ]] || { echo 'Refusing symlink RPM' >&2; exit 1; }
  arch=$(rpm -qp --qf '%{ARCH}' "$file")
  [[ $arch == x86_64 || $arch == noarch ]] || { echo "Wrong management RPM architecture: $file" >&2; exit 1; }
  timeout 120 rpmkeys --checksig --verbose "$file" > "$tmp/signature"
  grep -Eq 'Signature.*: OK$' "$tmp/signature" || { echo "No verified RPM signature: $file" >&2; exit 1; }
done
install -d -m 0755 /etc/yum.repos.d
staged=$(mktemp /etc/yum.repos.d/.foreman-import-XXXXXX)
printf '%s\n' "$content" > "$staged"; chmod 0644 "$staged"; mv -f -- "$staged" "$destination"; staged=''
printf 'Prepared %s from %s; no packages installed.\n' "$destination" "$repo_dir"
