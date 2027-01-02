#!/usr/bin/env bash
# Install one OS/CPU-specific imported Agent bundle; never register/download a repository.
set -euo pipefail
export LC_ALL=C
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
input=; apply=false
while (($#)); do
  case $1 in
    --help|-h) echo 'Usage: agent/install.sh --config bootstrap/config/agent/PLATFORM.json [--apply] (default: plan; explicit input required)'; exit 0;;
    --config) [[ $# -ge 2 ]] || exit 2; input=$2; shift 2;;
    --apply) apply=true; shift;;
    *) echo "Unknown argument: $1" >&2; exit 2;;
  esac
done
[[ -n $input ]] || { echo 'Select an Agent platform with --config bootstrap/config/agent/PLATFORM.json' >&2; exit 2; }
[[ -f $input ]] || { echo "Agent input not found: $input" >&2; exit 1; }
command -v jq >/dev/null || { echo 'jq is required' >&2; exit 1; }
jq -e 'type == "object"' "$input" >/dev/null
source "$root/lib/package-version.sh"
version_file=$root/config/version.json
jq -e '.agent | type == "object"' "$version_file" >/dev/null
get() { jq -r "$1 // empty" "$input"; }
errors=(); error() { errors+=("$1"); }
path() {
  local value=$1
  [[ -n $value ]] || return 1
  [[ $value == /* ]] || value=$root/$value
  [[ $value =~ ^/[A-Za-z0-9_./+-]+$ && /$value/ != */../* && /$value/ != */./* ]] || return 1
  printf '%s' "$value"
}
os=$(get .os.id); version=$(get .os.version); arch=$(get .os.architecture)
case $os/$version in ubuntu/22.04|ubuntu/24.04|ubuntu/26.04|rocky/8|rocky/9|amzn/2|amzn/2023) ;; *) error 'Unsupported Agent OS/version';; esac
[[ $arch == x86_64 || $arch == aarch64 ]] || error 'Unsupported Agent architecture'
pin=''
policy=$(jq -r --arg platform "$os-$version-$arch" '.agent[$platform] // empty' "$version_file")
version_policy_valid "$policy" || error 'Set the supported Agent platform version in config/version.json'
requested=$(get '.package_versions["openvox-agent"]')
if [[ -n $requested ]]; then
  version_matches "$policy" "$requested" || error 'Legacy Agent version conflicts with config/version.json'
  policy=$requested
fi
# Select artifacts from the declared OS/CPU, not the caller's current directory.
platform=$os-$version-$arch
bundle_path=$(get .packages.path)
if [[ -z $bundle_path ]]; then
  if [[ $platform =~ ^(ubuntu|rocky|amzn)-[0-9]+(\.[0-9]+)?-(x86_64|aarch64)$ ]]; then
    bundle_path=packages/agent/$platform
  else
    error 'Invalid Agent platform for artifact selection'
  fi
fi
bundle=$(path "$bundle_path") || { bundle=''; error 'Invalid Agent bundle path'; }
[[ -d $bundle && ! -L $bundle ]] || error 'Imported Agent bundle is missing or a symlink'
manifest_pin=$(get .packages.manifest_sha256)
manifest_record=''
if [[ $platform =~ ^(ubuntu|rocky|amzn)-[0-9]+(\.[0-9]+)?-(x86_64|aarch64)$ ]]; then
  manifest_record=$root/config/agent/$platform.manifest.sha256
  if [[ -z $manifest_pin && -f $manifest_record && ! -L $manifest_record ]]; then manifest_pin=$(<"$manifest_record"); fi
fi
[[ $manifest_pin =~ ^[a-fA-F0-9]{64}$ ]] || error "Prepare approved SHA256SUMS digest in config/agent/$platform.manifest.sha256"
[[ -f $bundle/SHA256SUMS && ! -L $bundle/SHA256SUMS ]] || error 'Prepare bundle/SHA256SUMS'
ext=rpm; [[ $os != ubuntu ]] || ext=deb
shopt -s nullglob
files=("$bundle"/*."$ext")
((${#files[@]})) || error "No .$ext files in the imported Agent bundle"
for file in "${files[@]}"; do [[ ! -L $file && ${file##*/} =~ ^[A-Za-z0-9][A-Za-z0-9_.+:~-]+\.$ext$ ]] || error 'Invalid package filename or symlink'; done
key=''; fingerprint=''
if [[ $ext == rpm ]]; then
  key_path=$(get .repository_key_files.openvox); key_path=${key_path:-config/keys/openvox.pub}
  key=$(path "$key_path") || { key=''; error 'Invalid OpenVox public key path'; }
  [[ -f $key && ! -L $key ]] || error 'Prepare the local OpenVox public key'
  fingerprint=$(get .repository_keys.openvox)
  approval=$root/config/keys/openvox.fingerprint
  if [[ -z $fingerprint && -f $approval && ! -L $approval ]]; then fingerprint=$(<"$approval"); fi
  [[ $fingerprint =~ ^[A-F0-9]{40}$ ]] || error "Set approved OpenVox primary fingerprint in $approval"
fi
if [[ $ext == deb ]]; then
  argv=(apt-get -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=- --no-download install -y --no-remove "${files[@]}")
else
  manager=dnf; [[ $os/$version != amzn/2 ]] || manager=yum
  argv=("$manager" '--disablerepo=*' --setopt=localpkg_gpgcheck=1 install -y "${files[@]}")
fi
# Read-only verification also runs during plan; never trust a manifest received with no approved hash.
verify_bundle() {
[[ $(sha256sum "$bundle/SHA256SUMS" | cut -d ' ' -f1) == "${manifest_pin,,}" ]] || { echo 'Approved manifest hash mismatch' >&2; return 1; }
# Check only package basenames inside this bundle, never paths supplied by the manifest.
declare -A hashes=()
while IFS= read -r line || [[ -n $line ]]; do
  [[ $line =~ ^([a-fA-F0-9]{64})[[:space:]]+\*?([A-Za-z0-9][A-Za-z0-9_.+:~-]+\.(rpm|deb))$ ]] || { echo 'Invalid manifest line; use package basenames only' >&2; return 1; }
  name=${BASH_REMATCH[2]}; [[ -z ${hashes[$name]+present} ]] || { echo 'Duplicate manifest entry' >&2; return 1; }; hashes[$name]=${BASH_REMATCH[1],,}
done < "$bundle/SHA256SUMS"
((${#hashes[@]}==${#files[@]})) || { echo 'Manifest must list every package in this bundle exactly once' >&2; return 1; }
for file in "${files[@]}"; do
  [[ $(sha256sum "$file" | cut -d ' ' -f1) == "${hashes[${file##*/}]:-missing}" ]] || { echo "Package hash mismatch: ${file##*/}" >&2; return 1; }
done
}
if ((${#errors[@]}==0)); then
  if ! verify_bundle; then error 'Imported bundle verification failed'; fi
fi
# Resolve broad product versions only after the approved bundle hash was verified.
if ((${#errors[@]}==0)); then
  if ! pin=$(version_resolve "$policy" openvox-agent "$bundle" "$ext"); then error 'Cannot resolve exact Agent version from version.json and the approved bundle'; fi
fi
unresolved='[]'; for issue in "${errors[@]}"; do unresolved=$(jq -c --arg issue "$issue" '. + [$issue]' <<<"$unresolved"); done
if ! $apply; then
  jq -n --argjson errors "$unresolved" --arg path "$bundle" --arg sha "$manifest_pin" --arg pin "$pin" --argjson argv "$(printf '%s\n' "${argv[@]}" | jq -Rsc 'split("\n")[:-1]')" '{action:"agent-install",mode:"plan",unresolved:$errors,operations:[{type:"verify_bundle",path:$path,manifest_sha256:$sha,agent_version:$pin},{type:"command",argv:$argv}]}'
  exit 0
fi
((${#errors[@]}==0)) || { printf '%s\n' "${errors[@]}" >&2; exit 1; }
[[ $EUID == 0 ]] || { echo '--apply requires root on the Agent node' >&2; exit 1; }
actual_id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); actual_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '"')
[[ $os != rocky ]] || actual_version=${actual_version%%.*}
[[ $actual_id/$actual_version/$(uname -m) == "$os/$version/$arch" ]] || { echo 'Target OS/CPU differs from input' >&2; exit 1; }
exec 9>/run/lock/foreman-openvox-bootstrap.lock; flock -n 9 || exit 1
if [[ $ext == rpm ]]; then
  tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
  install -d -m 0700 "$tmp/gnupg"
  GNUPGHOME=$tmp/gnupg gpg --batch --show-keys --with-colons "$key" > "$tmp/key-info"
  actual=$(awk -F: '$1=="pub"{primary=1;next} $1=="sub"{primary=0} $1=="fpr"&&primary{print $10;primary=0}' "$tmp/key-info")
  [[ $actual == "$fingerprint" ]] || { echo 'OpenVox primary fingerprint mismatch' >&2; exit 1; }
  timeout 120 rpm --import "$key"
fi
found=0
for file in "${files[@]}"; do
  if [[ $ext == deb ]]; then
    name=$(dpkg-deb -f "$file" Package); package_version=$(dpkg-deb -f "$file" Version); package_arch=$(dpkg-deb -f "$file" Architecture)
    expected_arch=amd64; [[ $arch != aarch64 ]] || expected_arch=arm64
    [[ $package_arch == "$expected_arch" || $package_arch == all ]] || { echo 'Wrong DEB architecture' >&2; exit 1; }
  else
    name=$(rpm -qp --qf '%{NAME}' "$file"); package_version=$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$file"); package_arch=$(rpm -qp --qf '%{ARCH}' "$file")
    [[ $package_arch == "$arch" || $package_arch == noarch ]] || { echo 'Wrong RPM architecture' >&2; exit 1; }
    timeout 120 rpmkeys --checksig --verbose "$file" > "$tmp/signature"
    grep -Eq 'Signature.*: OK$' "$tmp/signature" || { echo 'No verified RPM signature' >&2; exit 1; }
  fi
  if [[ $name == openvox-agent ]]; then [[ $package_version == "$pin" ]] || { echo 'Agent pin differs from imported package' >&2; exit 1; }; found=$((found+1)); fi
done
((found==1)) || { echo 'Bundle must contain exactly one openvox-agent package' >&2; exit 1; }
for legacy in puppet-agent puppetserver puppet-enterprise; do
  if [[ $ext == deb ]]; then
    [[ $(dpkg-query -W '-f=${db:Status-Status}' "$legacy" 2>/dev/null || true) != installed ]] || { echo "Explicit migration required for $legacy" >&2; exit 1; }
  elif rpm -q "$legacy" >/dev/null 2>&1; then echo "Explicit migration required for $legacy" >&2; exit 1; fi
done
# Suppress package service starts for DEB; certificate enrollment remains a separate step.
policy_owned=false
if [[ $ext == deb ]]; then
  [[ -e /usr/sbin/policy-rc.d || -L /usr/sbin/policy-rc.d ]] || { printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d; chmod 0755 /usr/sbin/policy-rc.d; policy_owned=true; }
  trap 'if $policy_owned; then rm -f /usr/sbin/policy-rc.d; fi' EXIT
fi
DEBIAN_FRONTEND=noninteractive timeout 3600 "${argv[@]}"
if [[ $ext == deb ]]; then actual=$(dpkg-query -W '-f=${Version}' openvox-agent); else actual=$(rpm -q --qf '%{VERSION}-%{RELEASE}' openvox-agent); fi
[[ $actual == "$pin" ]] || { echo 'Installed Agent version differs' >&2; exit 1; }
