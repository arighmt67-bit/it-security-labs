#!/bin/bash
# ============================================================
# Wazuh Active Response: Endpoint Isolation (Zero-Trust Containment)
# Author: Ari Rahmat Romadhon (arighmt67-bit)
# Triggered upon: Severity Level >= 10 (Rule 100102 / 100201)
# Action: Isolates compromised host while keeping Wazuh telemetry port alive.
# ============================================================

set -euo pipefail

ACTION="${1:-add}"
WAZUH_SERVER_IP="${2:-10.0.0.1}"
LOG_FILE="/var/ossec/logs/active-responses.log"

log_msg() {
    echo "$(date '+%Y/%m/%d %H:%M:%S') active-response-isolation: $*" >> "$LOG_FILE" 2>/dev/null || echo "$*"
}

log_msg "Invoked with action: $ACTION, server: $WAZUH_SERVER_IP"

case "$ACTION" in
    add)
        log_msg "CONTAINMENT INITIATED: Isolating host network..."
        
        # Check OS Type
        if command -v pfctl >/dev/null 2>&1; then
            # macOS Packet Filter (PF)
            log_msg "Applying macOS PF containment rules..."
            # Keep loopback and Wazuh ports (1514/1515) alive, block all other outbound/inbound
            cat <<EOF > /tmp/wazuh_isolation_pf.conf
set block-policy drop
set skip on lo0
pass out proto tcp to $WAZUH_SERVER_IP port 1514 keep state
pass out proto tcp to $WAZUH_SERVER_IP port 1515 keep state
block in all
block out all
EOF
            pfctl -e -f /tmp/wazuh_isolation_pf.conf 2>/dev/null || true
        elif command -v iptables >/dev/null 2>&1; then
            # Linux iptables
            log_msg "Applying Linux iptables containment rules..."
            iptables -P INPUT DROP
            iptables -P FORWARD DROP
            iptables -P OUTPUT DROP
            iptables -A INPUT -i lo -j ACCEPT
            iptables -A OUTPUT -o lo -j ACCEPT
            iptables -A OUTPUT -p tcp -d "$WAZUH_SERVER_IP" --dport 1514 -j ACCEPT
            iptables -A INPUT -p tcp -s "$WAZUH_SERVER_IP" --sport 1514 -m state --state ESTABLISHED -j ACCEPT
        fi
        log_msg "HOST ISOLATED: Only Wazuh C2 telemetry remains active."
        ;;

    delete)
        log_msg "CONTAINMENT ROLLBACK: Restoring normal network traffic..."
        if command -v pfctl >/dev/null 2>&1; then
            pfctl -d 2>/dev/null || true
            rm -f /tmp/wazuh_isolation_pf.conf
        elif command -v iptables >/dev/null 2>&1; then
            iptables -P INPUT ACCEPT
            iptables -P FORWARD ACCEPT
            iptables -P OUTPUT ACCEPT
            iptables -F
        fi
        log_msg "HOST RESTORED: Full network access recovered."
        ;;

    *)
        log_msg "ERROR: Unknown action: $ACTION"
        exit 1
        ;;
esac

exit 0
