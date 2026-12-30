#!/usr/bin/env bash
# Turn on automatic SECURITY updates (no automatic reboot) and prove the config with a dry run.
# Usage (inside the VM): sudo ./enable-auto-security-updates.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

apt-get install -y -qq unattended-upgrades >/dev/null
install -m 0644 "$HERE/../config/52unattended-upgrades-security" /etc/apt/apt.conf.d/52unattended-upgrades-security
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

systemctl enable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null
systemctl enable --now unattended-upgrades.service >/dev/null

echo "== Timers"
systemctl list-timers apt-daily.timer apt-daily-upgrade.timer --no-pager | head -4
echo "== Allowed origins (dry run)"
unattended-upgrade --dry-run --debug 2>&1 | grep -E "Allowed origins|Checking|No packages found|Packages that will be upgraded" | head -8
