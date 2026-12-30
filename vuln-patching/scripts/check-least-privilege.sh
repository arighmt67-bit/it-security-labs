#!/usr/bin/env bash
# Show that the patchadmin account is limited to the patching commands.
# Each attempt below must be DENIED by sudo; the script exits 1 if any of them succeeds.
# Usage (inside the VM, as ubuntu): ./check-least-privilege.sh
set -uo pipefail

fail=0
try() {
  if sudo -u patchadmin -- sudo -n "$@" >/dev/null 2>&1; then
    echo "FAIL  allowed: $*"; fail=1
  else
    echo "PASS  denied:  $*"
  fi
}

try /bin/bash -c id
try /usr/bin/cat /etc/shadow
try /usr/sbin/useradd backdoor
try /usr/bin/apt-get install -y netcat-openbsd
try /usr/bin/vi /etc/sudoers

echo
echo "Allowed list:"
sudo -l -U patchadmin | sed -n '/may run/,$p'
exit "$fail"
