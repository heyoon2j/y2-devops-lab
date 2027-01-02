#!/usr/bin/env bash
# Shared package-version policy; no downloads, package installation or trust-store changes.
version_policy_valid() {
  [[ $1 == '16.*' || $1 =~ ^[0-9][A-Za-z0-9.+:~_-]*$ ]]
}
version_matches() {
  local policy=$1 actual=$2
  [[ $actual =~ ^[0-9][A-Za-z0-9.+:~_-]*$ ]] || return 1
  if [[ $policy == '16.*' ]]; then
    [[ $actual =~ ^16\.[0-9]+([.][0-9]+)?(-[A-Za-z0-9.+:~_-]+)?$ ]]
  elif [[ $policy == *-* ]]; then
    [[ $actual == "$policy" ]]
  else
    [[ $actual == "$policy" || $actual == "$policy-"* ]]
  fi
}
version_resolve() {
  local policy=$1 package=$2 directory=$3 extension=$4
  version_policy_valid "$policy" || { echo "Invalid version policy for $package" >&2; return 1; }
  # A full VERSION-RELEASE can also be installed from an approved internal repository.
  if [[ $policy == *-* ]]; then printf '%s' "$policy"; return; fi
  local tool=rpm file name actual found='' count=0
  [[ $extension != deb ]] || tool=dpkg-deb
  command -v "$tool" >/dev/null || { echo "Install $tool to inspect the approved $package bundle" >&2; return 1; }
  for file in "$directory"/*."$extension"; do
    [[ -f $file ]] || continue
    [[ ! -L $file ]] || { echo 'Refusing symlink package during version resolution' >&2; return 1; }
    if [[ $extension == deb ]]; then
      name=$(dpkg-deb -f "$file" Package) || return 1
      actual=$(dpkg-deb -f "$file" Version) || return 1
    else
      name=$(rpm -qp --qf '%{NAME}' "$file") || return 1
      actual=$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$file") || return 1
    fi
    [[ $name == "$package" ]] || continue
    version_matches "$policy" "$actual" || { echo "$package does not match version.json policy $policy" >&2; return 1; }
    found=$actual; count=$((count+1))
  done
  ((count == 1)) || { echo "Prepare exactly one $package RPM/DEB matching $policy, or pin its full version in config/version.json" >&2; return 1; }
  printf '%s' "$found"
}
