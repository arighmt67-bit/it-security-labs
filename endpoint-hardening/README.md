# Endpoint Hardening Lab (macOS + Windows)

Provisioning and hardening scripts for company laptops, written while I was doing IT Support work.
This public copy is **sanitized**: the Wazuh manager address, the registration password, internal
download links and the real department list were removed. Every secret is now read from environment
variables. It's a lab/portfolio repo, not a product.

## What the scripts do

| Script | Platform | What it does |
| --- | --- | --- |
| `scripts/provision-macos-zerotrust.sh` | macOS (run with sudo) | Interactive menu: create a local user (standard or admin, via `sysadminctl`), install the Wazuh agent, block USB mass storage, set screen auto-lock, and sinkhole malware domains in `/etc/hosts` |
| `scripts/provision-windows-zerotrust.ps1` | Windows 11 (admin) | Same idea for Windows: local user, apps via winget, Wazuh agent, Sysmon (SwiftOnSecurity config) + active response, USBSTOR lockdown, screen lock, malware domain blocklist, plus `-UnlockUSB` / `-UnblockMalware` rollback switches |
| `scripts/windows_usb_dlp_lockdown.ps1` | Windows (admin) | Smaller script: USB write-protect via registry, Wazuh agent, Sysmon |
| `scripts/user_apps_autoupdate.sh` | macOS (no sudo) | Updates user-space apps (Chrome, Zoom, WhatsApp, AnyDesk, ...) from vendor download URLs |
| `scripts/macos_battery_resource_tuner.sh` | macOS (no sudo) | Trims background processes and Chrome to save battery/RAM on 8 GB machines |

Malware blocklist source: abuse.ch URLhaus and ThreatFox host files, refreshed by a LaunchDaemon (macOS)
or a scheduled task (Windows).

## Running it

```bash
export WAZUH_MANAGER=wazuh.lab.example
export WAZUH_REGISTRATION_PASSWORD='...'   # from your own Wazuh manager
sudo -E ./scripts/provision-macos-zerotrust.sh
```

```powershell
$env:WAZUH_MANAGER = "wazuh.lab.example"
$env:WAZUH_REGISTRATION_PASSWORD = "..."
$env:AR_ZIP_URL = "https://.../auto_respond.zip"   # optional, your own active-response bundle
.\scripts\provision-windows-zerotrust.ps1          # or -SkipWazuh to skip the agent
```

The scripts stop with an error if the Wazuh variables are missing, instead of falling back to a default.

## What is checked

- CI (repo root workflow): ShellCheck (errors only), `bash -n`, PowerShell parser on every `.ps1`, and Gitleaks on every push.
- The original (internal) versions were used to provision real laptops. This sanitized copy was only
  re-checked for syntax and secrets; it has not been re-run on a fresh machine.

## Limitations

- USB lockdown on macOS has no MDM behind it, so a local admin can undo it.
- The `/etc/hosts` sinkhole only blocks domains, not IPs, and can be edited by an admin.
- `user_apps_autoupdate.sh` downloads from vendor URLs over HTTPS but does not verify checksums or signatures.
- No automated tests beyond linting.

Control mapping (MITRE ATT&CK, CIS v8, ISO 27001:2022 Annex A): [`compliance/mitre_cis_mapping.md`](compliance/mitre_cis_mapping.md)
