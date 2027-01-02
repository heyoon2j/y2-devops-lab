#!/usr/bin/env bash
# Text metadata fixtures exercise read-only plans only; never install or verify fake RPM signatures.
set -euo pipefail
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
root=$tmp/bootstrap
mkdir -p "$root"/{lib,agent,server,config/agent,config/keys,config/server/package-lists,packages/rpm/repodata} "$tmp/bin"
cp "$project"/bootstrap/lib/*.sh "$root/lib/"
cp "$project"/bootstrap/agent/install.sh "$root/agent/"
cp "$project"/bootstrap/server/{foreman-install,openvox-install}.sh "$root/server/"
cp "$project"/bootstrap/config/version.json "$root/config/"
cp "$project"/bootstrap/config/server/server_active.json "$root/config/server/"
cp "$project"/bootstrap/config/server/package-lists/*.json "$root/config/server/package-lists/"
printf 'fixture metadata only\n' > "$root/packages/rpm/repodata/repomd.xml"
printf 'fixture key only\n' > "$root/config/keys/openvox.pub"
printf 'B%.0s' {1..40} > "$root/config/keys/openvox.fingerprint"
cat > "$tmp/bin/rpm" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == -qp && $2 == --qf ]] || exit 70
read -r name version arch < "$4"
case $3 in '%{NAME}') printf '%s' "$name";; '%{VERSION}-%{RELEASE}') printf '%s' "$version";; '%{ARCH}') printf '%s' "$arch";; *) exit 71;; esac
EOF
cat > "$tmp/bin/dpkg-deb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == -f ]] || exit 70
read -r name version arch < "$2"
case $3 in Package) printf '%s' "$name";; Version) printf '%s' "$version";; Architecture) printf '%s' "$arch";; *) exit 71;; esac
EOF
chmod +x "$tmp/bin/rpm" "$tmp/bin/dpkg-deb"
export PATH="$tmp/bin:$PATH"
source "$root/lib/package-version.sh"
version_matches '16.*' '16.9-1.fixture'
version_matches '16.16' '16.16-1.fixture'
! version_matches '16.16' '16.15-1.fixture'
! version_matches '16.*' '17.1-1.fixture'
! version_matches '16.*' '16.evil-1'
version_matches '9.4.0' '9.4.0-2.el8'
! version_matches '9.4.0' '9.4.1-1.el8'
version_matches '9.4.0-1.el9' '9.4.0-1.el9'
! version_matches '9.4.0-1.el9' '9.4.0-1.el9-extra'
! version_policy_valid '*'
! version_policy_valid '16.*;id'
for platform in ubuntu-22.04-x86_64 rocky-8-aarch64 rocky-9-x86_64 amzn-2-x86_64; do
  input=$root/config/agent/$platform.json
  cp "$project/bootstrap/config/agent/$platform.json" "$input"
  jq -e 'has("package_versions") | not' "$input" >/dev/null
  bundle=$root/packages/agent/$platform
  mkdir -p "$bundle"
  ext=rpm; [[ $platform != ubuntu-* ]] || ext=deb
  expected=9.4.0-2.fixture
  [[ $platform != amzn-2-* ]] || expected=8.33.0-1.fixture
  [[ $platform != rocky-9-x86_64 ]] || expected=9.4.0-1.el9
  printf 'openvox-agent %s x86_64\n' "$expected" > "$bundle/agent.$ext"
  (cd "$bundle"; sha256sum "agent.$ext" > SHA256SUMS)
  sha256sum "$bundle/SHA256SUMS" | cut -d ' ' -f1 > "$root/config/agent/$platform.manifest.sha256"
  before=$(sha256sum "$input")
  bash "$root/agent/install.sh" --config "$input" > "$tmp/agent.json"
  jq -e --arg expected "$expected" '.unresolved == [] and .operations[0].agent_version == $expected' "$tmp/agent.json" >/dev/null
  [[ $(sha256sum "$input") == "$before" ]]
done
# A valid manifest does not permit silently choosing between two Agent versions.
platform=ubuntu-22.04-x86_64
bundle=$root/packages/agent/$platform
cp "$bundle/agent.deb" "$bundle/duplicate.deb"
(cd "$bundle"; sha256sum *.deb > SHA256SUMS)
sha256sum "$bundle/SHA256SUMS" | cut -d ' ' -f1 > "$root/config/agent/$platform.manifest.sha256"
bash "$root/agent/install.sh" --config "$root/config/agent/$platform.json" > "$tmp/duplicate.json"
jq -e '.unresolved | length > 0' "$tmp/duplicate.json" >/dev/null
# The default server plan consumes the exact approved release from the common policy.
expected_pg=$(jq -r '.server["postgresql-server"]' "$root/config/version.json")
bash "$root/server/foreman-install.sh" > "$tmp/exact-server.json"
jq -e --arg expected "$expected_pg" '.unresolved == [] and .operations[0].pins["postgresql-server"] == $expected' "$tmp/exact-server.json" >/dev/null
# Exercise optional minor-only resolution in the disposable fixture policy.
jq '.server["postgresql-server"]="16.16"' "$root/config/version.json" > "$tmp/minor-policy.json"
mv "$tmp/minor-policy.json" "$root/config/version.json"
# PostgreSQL full VERSION-RELEASE is pinned from one approved local 16.x artifact.
printf 'postgresql-server 16.16-1.fixture x86_64\n' > "$root/packages/rpm/postgresql-server.rpm"
bash "$root/server/foreman-install.sh" > "$tmp/server.json"
jq -e '.unresolved == [] and .operations[0].pins["postgresql-server"] == "16.16-1.fixture"' "$tmp/server.json" >/dev/null
printf 'postgresql-server 16.16-2.fixture x86_64\n' > "$root/packages/rpm/postgresql-server-other.rpm"
bash "$root/server/foreman-install.sh" > "$tmp/server-duplicate.json"
jq -e '.unresolved | length > 0' "$tmp/server-duplicate.json" >/dev/null
rm "$root/packages/rpm/postgresql-server-other.rpm"
# Earlier minors are also rejected by the selected security-fix baseline.
printf 'postgresql-server 16.15-1.fixture x86_64\n' > "$root/packages/rpm/postgresql-server.rpm"
bash "$root/server/foreman-install.sh" > "$tmp/server-old-minor.json"
jq -e '.unresolved | length > 0' "$tmp/server-old-minor.json" >/dev/null
jq '.package_versions["postgresql-server"]="16.15-1.fixture"' "$root/config/server/server_active.json" > "$tmp/legacy-downgrade.json"
bash "$root/server/foreman-install.sh" --config "$tmp/legacy-downgrade.json" > "$tmp/server-legacy-downgrade.json"
jq -e '.unresolved | length > 0' "$tmp/server-legacy-downgrade.json" >/dev/null
# Unsupported PostgreSQL major is rejected before an installation command can run.
printf 'postgresql-server 17.1-1.fixture x86_64\n' > "$root/packages/rpm/postgresql-server.rpm"
bash "$root/server/foreman-install.sh" > "$tmp/server-major.json"
jq -e '.unresolved | length > 0' "$tmp/server-major.json" >/dev/null
# One common file controls server pins, without changing a node's JSON.
jq '.server["openvox-server"]="9.3.0-1.el9"' "$root/config/version.json" > "$tmp/version.json"
mv "$tmp/version.json" "$root/config/version.json"
bash "$root/server/openvox-install.sh" > "$tmp/changed-server.json"
jq -e '.unresolved == [] and .operations[0].pins["openvox-server"] == "9.3.0-1.el9"' "$tmp/changed-server.json" >/dev/null
printf 'PASS: one version source, exact/product/major policies, AL2 exception, metadata resolution, duplicate/wrong-major rejection, and unchanged node JSON. No apply performed.\n'
