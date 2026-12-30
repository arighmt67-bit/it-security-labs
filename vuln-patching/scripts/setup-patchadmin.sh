#!/usr/bin/env bash
# Create a dedicated patching account that may run ONLY the apt commands needed to patch.
# Every sudo call by this account is written to its own log file.
# Usage (inside the VM): sudo ./setup-patchadmin.sh
set -euo pipefail

USER_NAME="patchadmin"
SUDOERS_FILE="/etc/sudoers.d/90-patchadmin"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! id "$USER_NAME" >/dev/null 2>&1; then
  useradd --create-home --shell /bin/bash "$USER_NAME"
  passwd --lock "$USER_NAME" >/dev/null     # no password login; reach it only via `sudo -iu patchadmin`
fi

tmp="$(mktemp)"
cp "$HERE/../config/sudoers-patchadmin" "$tmp"
visudo -cf "$tmp"                           # refuse to install a broken sudoers file
install -m 0440 -o root -g root "$tmp" "$SUDOERS_FILE"
rm -f "$tmp"
touch /var/log/sudo-patchadmin.log && chmod 0600 /var/log/sudo-patchadmin.log

echo "Installed $SUDOERS_FILE:"
sudo -l -U "$USER_NAME"
