#!/usr/bin/env bash
# Compatibility name: both products now use the imported local RPM repository.
set -euo pipefail
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec bash "$script_dir/repo.sh" "$@"
