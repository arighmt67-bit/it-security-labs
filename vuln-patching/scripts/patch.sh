#!/usr/bin/env bash
# Patch the machine as the restricted patchadmin account (not as root or ubuntu).
# Usage (inside the VM, as ubuntu): ./patch.sh
set -euo pipefail

run() { sudo -u patchadmin -- sudo -n DEBIAN_FRONTEND=noninteractive "$@"; }

echo "== Patching as $(sudo -u patchadmin id -un) =="
run /usr/bin/apt-get update
run /usr/bin/apt-get -y upgrade
run /usr/bin/apt-get -y dist-upgrade
run /usr/bin/apt-get -y autoremove --purge

if [ -f /var/run/reboot-required ]; then
  echo "Reboot required by:"; cat /var/run/reboot-required.pkgs 2>/dev/null || true
fi
