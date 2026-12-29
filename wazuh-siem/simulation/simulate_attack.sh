#!/bin/bash
# ============================================================
# MITRE ATT&CK Attack Simulation Suite (Safe / Educational)
# Tests custom Wazuh Detection Rules & Validates Telemetry Ingestion
# ============================================================

set -uo pipefail

echo "=========================================================="
echo "  Wazuh Detection Rule Validation & Attack Simulation     "
echo "=========================================================="
echo ""

echo "[TEST 1] Triggering MITRE T1548.003 (Sudoers Violation)..."
# Simulating unauthorized user attempting sudo
logger -p auth.alert "sudo: labuser : labuser is not in the sudoers file.  This incident will be reported. ; TTY=ttys001 ; PWD=/Users/billyyehezkiel ; USER=root ; COMMAND=/bin/bash"
echo "         Log emitted to syslog / auth.log."

echo "[TEST 2] Triggering MITRE T1105 (Suspicious Binary Ingress to /tmp)..."
# Simulating ingress tool transfer without executing dangerous payload
logger -p daemon.notice "audit[process]: curl -sSL -O /tmp/malicious_agent.bin"
echo "         Log emitted to audit / process telemetry."

echo "[TEST 3] Triggering MITRE T1052.001 (Unauthorized USB Removable Storage)..."
# Simulating DLP / USB attach event
logger -p kern.warning "storage: USB Mass Storage device detected: Vendor=Sandisk ID=0781:5583 Serial=4C530001"
echo "         Log emitted to kernel / storage telemetry."

echo ""
echo "[STATUS] All 3 simulation logs emitted successfully!"
echo "         Wazuh Manager can now parse these via wazuh-logtest."
