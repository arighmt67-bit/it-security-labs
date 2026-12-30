# IT Security Labs

[![CI](https://github.com/arighmt67-bit/it-security-labs/actions/workflows/ci.yml/badge.svg)](https://github.com/arighmt67-bit/it-security-labs/actions/workflows/ci.yml)

Home-lab security work in one repo. Three parts, each with its own README:

| Folder | What it is | How it is checked |
| --- | --- | --- |
| [`wazuh-siem/`](wazuh-siem/) | Custom Wazuh rules and decoders (sudo abuse, downloads to `/tmp`, USB storage, Cloudflare WAF logs) plus an active-response script | `tests/run_logtest.sh` runs sample logs through `wazuh-logtest` in a Wazuh 4.14 container (CI and local) |
| [`endpoint-hardening/`](endpoint-hardening/) | macOS and Windows laptop provisioning/hardening scripts, sanitized from my IT Support work | ShellCheck, `bash -n`, PowerShell parser |
| [`vuln-patching/`](vuln-patching/) | Trivy scan → patch through a sudo-restricted `patchadmin` account → rescan on an Ubuntu 22.04 VM; fixable findings 3,166 → 0, plus Wazuh rule 100601 for misuse of the patching account | Run once on a Multipass VM (30 Dec 2026), evidence committed; scripts go through ShellCheck and rule 100601 through `wazuh-logtest` in CI |
| [`cloudflare-waf/`](cloudflare-waf/) | Terraform for Cloudflare rate limiting and custom WAF rules, plus a script that builds NGINX real-IP config and an AWS SG payload from Cloudflare's IP list | `terraform validate`, Python syntax check. **Never applied to a live zone.** |

Every push also runs Gitleaks over the full history.

This is a portfolio/lab repo. Nothing here has been run in a production environment.

## Author

Ari Rahmat Romadhon, [@arighmt67-bit](https://github.com/arighmt67-bit)
