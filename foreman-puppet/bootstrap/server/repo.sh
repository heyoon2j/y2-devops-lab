#!/usr/bin/env bash
# Default Rocky management workflow: imported RPMs -> local file:// repository.
set -euo pipefail
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec bash "$script_dir/../lib/local-repo.sh" "$@"
