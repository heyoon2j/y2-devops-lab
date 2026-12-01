#!/usr/bin/env bash
# Read-only platform inventory. No sudo, network, package installation or repo refresh.
# Run: bash scripts/collect-offline-platform.sh > platform-report.txt
set -euo pipefail
export LC_ALL=C
for tool in rpm uname awk; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done
printf '[os-release]\n'
if [[ -r /etc/os-release ]]; then
  # Only public OS identifiers; never source arbitrary input or print repo credentials.
  awk '/^(ID|VERSION_ID|PRETTY_NAME|PLATFORM_ID)=/' /etc/os-release
fi
printf '\n[architecture]\n'
uname -m
printf '\n[rpm-platform]\n'
rpm --eval '%{_arch} %{_host_cpu} %{?rhel}'
printf '\n[installed-packages]\n'
rpm -qa --qf '%{NAME}\t%{EPOCHNUM}:%{VERSION}-%{RELEASE}\t%{ARCH}\n' | LC_ALL=C sort
printf '\n[module-state]\n'
# Inspect local module state only. Do not run dnf, which may refresh repo metadata.
shopt -s nullglob
for module_file in /etc/dnf/modules.d/*.module; do
  printf 'module_file=%s\n' "${module_file##*/}"
  if [[ -r $module_file ]]; then
    awk '/^\[/ || /^[[:space:]]*(name|stream|profiles|state)[[:space:]]*=/' "$module_file"
  else
    printf 'unreadable\n'
  fi
done
printf '\n[limits]\n'
printf 'Inventory only: no product support, dependency resolution or installation verified.\n'
printf 'Repository URLs, credentials, host identity and private keys are not collected.\n'
