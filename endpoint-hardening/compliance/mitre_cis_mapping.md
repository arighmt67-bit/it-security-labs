# Control mapping

Which risk each script addresses. "Partial" means the control helps but does not fully cover the requirement.

| Script / feature | MITRE ATT&CK | CIS Controls v8 | ISO/IEC 27001:2022 Annex A | Coverage |
| --- | --- | --- | --- | --- |
| Standard (non-admin) user creation | T1548 Abuse Elevation Control | 5.4 Restrict admin privileges | A.8.2 Privileged access rights | Partial (admin can still be chosen in the menu) |
| USB mass storage lockdown | T1052.001 Exfiltration over USB | 10.3 Disable autorun / removable media | A.7.10 Storage media, A.8.12 Data leakage prevention | Partial (no MDM, admin can revert) |
| Screen auto-lock | — | 4.3 Automatic session locking | A.7.7 Clear desk and clear screen, A.8.1 User endpoint devices | Yes |
| Malware domain sinkhole (abuse.ch) | T1071.001 Web protocols (C2) | 9.3 DNS filtering | A.8.7 Protection against malware, A.8.23 Web filtering | Partial (domains only) |
| Wazuh agent + Sysmon | Detection for many techniques | 8.2 Collect audit logs | A.8.15 Logging, A.8.16 Monitoring activities | Agent install only; rules live in the SIEM repo |
| User-space app updater | T1203 Exploitation for client execution | 7.4 Automated application patching | A.8.8 Management of technical vulnerabilities | Partial (no signature check) |
