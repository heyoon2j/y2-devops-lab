#!/usr/bin/env bash
# Read-only plans against disposable text fixtures; never install packages or modify /etc.
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
root=$tmp/bootstrap
mkdir -p "$root"/{lib,agent,server,config/keys,config/agent,config/server/package-lists,packages/rpm/repodata}
cp "$project"/bootstrap/lib/*.sh "$root/lib/"
cp "$project"/bootstrap/agent/{install,config}.sh "$root/agent/"
cp "$project"/bootstrap/server/{repo,openvox-install,foreman-install}.sh "$root/server/"
cp "$project"/bootstrap/config/version.json "$root/config/"
cp "$project"/bootstrap/config/server/server_{active,standby}.json "$root/config/server/"
cp "$project"/bootstrap/config/server/package-lists/*.json "$root/config/server/package-lists/"
printf 'plan fixture only; never a public key\n' > "$root/config/keys/foreman.pub"
cp "$root/config/keys/foreman.pub" "$root/config/keys/openvox.pub"
printf 'A%.0s' {1..40} > "$root/config/keys/foreman.fingerprint"
printf 'B%.0s' {1..40} > "$root/config/keys/openvox.fingerprint"
printf 'plan fixture only; never RPM metadata\n' > "$root/packages/rpm/repodata/repomd.xml"
printf 'plan fixture only; never install\n' > "$root/packages/rpm/fixture.rpm"
ready() { jq -e '.mode == "plan" and .unresolved == []' "$1" >/dev/null; }
blocked() { jq -e '.mode == "plan" and (.unresolved | length > 0)' "$1" >/dev/null; }
agent_plan() { bash "$root/agent/install.sh" --config "$root/config/input.json" > "$tmp/agent-plan.json"; }
# Agent stages must never silently pick an OS/CPU when the caller omitted --config.
for stage in install config; do
  if bash "$root/agent/$stage.sh" > "$tmp/no-input.out" 2> "$tmp/no-input.err"; then
    echo "Agent $stage accepted an implicit platform" >&2; exit 1
  fi
  grep -q -- '--config' "$tmp/no-input.err"
done
# All declared OS/CPU combinations derive bundle and approval paths from JSON metadata.
count=0
for input in "$project"/bootstrap/config/agent/*.json; do
  platform=${input##*/}; platform=${platform%.json}
  os=$(jq -r '.os.id' "$input"); version=$(jq -r '.os.version' "$input")
  baseline=$(jq -r --arg platform "$platform" '.agent[$platform] // "9.4.0"' "$root/config/version.json")
  pin=$baseline; [[ $pin == *-* ]] || pin=$pin-1
  jq --arg pin "$pin" '.package_versions["openvox-agent"]=$pin' "$input" > "$root/config/input.json"
  bundle=$root/packages/agent/$platform
  mkdir -p "$bundle"
  ext=rpm; [[ $os != ubuntu ]] || ext=deb
  printf 'plan fixture only; never install\n' > "$bundle/fixture.$ext"
  (cd "$bundle"; sha256sum "fixture.$ext" > SHA256SUMS)
  sha256sum "$bundle/SHA256SUMS" | cut -d ' ' -f1 > "$root/config/agent/$platform.manifest.sha256"
  agent_plan
  if [[ $os/$version == ubuntu/20.04 ]]; then
    jq -e '.unresolved | index("Unsupported Agent OS/version") != null' "$tmp/agent-plan.json" >/dev/null
  else
    ready "$tmp/agent-plan.json"
  fi
  jq -e --arg path "$bundle" '.operations[0].path == $path' "$tmp/agent-plan.json" >/dev/null
  count=$((count+1))
done
# Use the final Ubuntu26 fixture to test failed integrity approvals without RPM dependencies.
approval=$root/config/agent/$platform.manifest.sha256
cp "$approval" "$tmp/approved-hash"
printf 'tampered\n' >> "$bundle/fixture.$ext"
agent_plan; blocked "$tmp/agent-plan.json"
printf 'plan fixture only; never install\n' > "$bundle/fixture.$ext"
printf '0%.0s' {1..64} > "$approval"
agent_plan; blocked "$tmp/agent-plan.json"
rm "$approval"
agent_plan; blocked "$tmp/agent-plan.json"
ln -s "$tmp/approved-hash" "$approval"
agent_plan; blocked "$tmp/agent-plan.json"
rm "$approval"; cp "$tmp/approved-hash" "$approval"
agent_plan; ready "$tmp/agent-plan.json"
# Existing private JSON paths/pins continue to work; invalid explicit values must not fall back.
jq --arg path "$bundle" --arg sha "$(<"$approval")" '.packages={path:$path,manifest_sha256:$sha}' "$root/config/input.json" > "$tmp/legacy.json"
bash "$root/agent/install.sh" --config "$tmp/legacy.json" > "$tmp/legacy-plan.json"
ready "$tmp/legacy-plan.json"
jq '.packages.path="../escape"' "$tmp/legacy.json" > "$tmp/bad.json"
bash "$root/agent/install.sh" --config "$tmp/bad.json" > "$tmp/legacy-plan.json"
blocked "$tmp/legacy-plan.json"
# Management stages use fixed RPM/key paths and separate fingerprint approvals.
(cd /; bash "$root/server/repo.sh") > "$tmp/repo-plan.json"; ready "$tmp/repo-plan.json"
jq -e --arg path "$root/config/keys/foreman.pub" '.operations[0].path == $path' "$tmp/repo-plan.json" >/dev/null
jq -e --arg path "file://$root/packages/rpm" '.operations[-1].content | contains($path)' "$tmp/repo-plan.json" >/dev/null
bash "$root/server/openvox-install.sh" > "$tmp/install-plan.json"; ready "$tmp/install-plan.json"
jq -e --arg arg "--setopt=foreman-import.baseurl=file://$root/packages/rpm" '.operations[0].repository_args | index($arg) != null' "$tmp/install-plan.json" >/dev/null
cp "$root/config/keys/foreman.fingerprint" "$tmp/approved-fingerprint"
printf 'invalid\n' > "$root/config/keys/foreman.fingerprint"
bash "$root/server/repo.sh" > "$tmp/repo-plan.json"; blocked "$tmp/repo-plan.json"
rm "$root/config/keys/foreman.fingerprint"
ln -s "$tmp/approved-fingerprint" "$root/config/keys/foreman.fingerprint"
bash "$root/server/repo.sh" > "$tmp/repo-plan.json"; blocked "$tmp/repo-plan.json"
rm "$root/config/keys/foreman.fingerprint"; cp "$tmp/approved-fingerprint" "$root/config/keys/foreman.fingerprint"
# An explicitly configured legacy .asc filename remains supported.
cp "$root/config/keys/foreman.pub" "$root/config/keys/foreman.asc"
jq '.repository_key_files={foreman:"config/keys/foreman.asc"}' "$root/config/server/server_active.json" > "$tmp/legacy-server.json"
bash "$root/server/repo.sh" --config "$tmp/legacy-server.json" > "$tmp/repo-plan.json"; ready "$tmp/repo-plan.json"
jq -e --arg path "$root/config/keys/foreman.asc" '.operations[0].path == $path' "$tmp/repo-plan.json" >/dev/null
# RPM Agent must have approved key/fingerprint files even though the bundle manifest matches.
jq '.os={id:"rocky",version:"9",architecture:"x86_64"} | .package_versions["openvox-agent"]="9.4.0-1.el9"' "$root/config/input.json" > "$tmp/rpm.json"
bash "$root/agent/install.sh" --config "$tmp/rpm.json" > "$tmp/rpm-plan.json"; ready "$tmp/rpm-plan.json"
cp "$root/config/keys/openvox.fingerprint" "$tmp/approved-openvox"
printf 'invalid\n' > "$root/config/keys/openvox.fingerprint"
bash "$root/agent/install.sh" --config "$tmp/rpm.json" > "$tmp/rpm-plan.json"; blocked "$tmp/rpm-plan.json"
cp "$tmp/approved-openvox" "$root/config/keys/openvox.fingerprint"
rm "$root/config/keys/openvox.pub"
bash "$root/agent/install.sh" --config "$tmp/rpm.json" > "$tmp/rpm-plan.json"; blocked "$tmp/rpm-plan.json"

# The role-specific input may also prepare packages without implicitly selecting Active.
bash "$root/server/openvox-install.sh" --config "$root/config/server/server_standby.json" > "$tmp/standby-packages.json"
ready "$tmp/standby-packages.json"
printf 'PASS: %s platform plans; integrity approvals, missing/symlink records, fixed paths, RPM key requirements and legacy inputs. No apply performed.\n' "$count"
