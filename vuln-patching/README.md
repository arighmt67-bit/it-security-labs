# Vulnerability Scan → Patch → Rescan, through a Least-Privilege Patching Account

Home lab, run on 30 Dec 2026 on an Ubuntu 22.04 VM (Multipass, arm64, 2 vCPU / 2 GB) on a MacBook Air M3.

The goal is the server side of vulnerability management: find what is vulnerable in the OS, patch it **without using root or a full-sudo admin**, prove the patch worked with a second scan, and make sure the patching account cannot be misused without someone noticing.

## Result

From [`evidence/before-after.md`](evidence/before-after.md) (Trivy 0.77.0, OS packages only, unique CVE+package pairs):

| | Before | After |
| --- | ---: | ---: |
| Findings **with a fix available** | **3,166** | **0** |
| of which CRITICAL + HIGH with a fix | 798 | 0 |
| All findings (including ones Ubuntu has not fixed yet) | 12,717 | 9,551 |
| Running kernel | 5.15.0-208-generic | 5.15.0-217-generic |

- 44 packages upgraded and 4 installed (new kernel) in one patch run, then a reboot. See [`patch-run-summary.txt`](evidence/patch-run-summary.txt).
- All 798 fixable CRITICAL/HIGH findings were in kernel packages. None of the other packages had a CRITICAL or HIGH finding.
- **The 9,551 that remain have no fixed version published by Ubuntu yet.** Patching cannot remove them. For those, the next steps would be tracking (the Ubuntu CVE tracker), compensating controls, or accepting the risk on record. They are not "done".

### Lesson learned on the way: the old kernel kept the count high
The first rescan showed **more** findings than before (21,860). The new kernel was installed and running, but the old 5.15.0-208 image and headers were still on disk, so Trivy counted both kernels. `apt-get autoremove` did not remove them because the running kernel at the time was still the old one. After the reboot, I checked that `uname -r` showed the new kernel, purged the old one, and scanned again. That third scan is the result above. **A patch is not finished until the old vulnerable version is gone and a rescan confirms it.**

## Least privilege for the patching account

[`config/sudoers-patchadmin`](config/sudoers-patchadmin) lets `patchadmin` run exactly six commands as root: `apt-get update`, `-y upgrade`, `-y dist-upgrade`, `-y autoremove --purge`, an unattended-upgrade dry run, and `reboot`. The account has a locked password, so it can only be reached through `sudo -iu patchadmin` by an existing admin. [`scripts/setup-patchadmin.sh`](scripts/setup-patchadmin.sh) checks the file with `visudo -c` before installing it.

[`scripts/check-least-privilege.sh`](scripts/check-least-privilege.sh) tries five things the account must **not** be able to do, and exits 1 if any of them work ([output](evidence/least-privilege-check.txt)):

```
PASS  denied:  /bin/bash -c id
PASS  denied:  /usr/bin/cat /etc/shadow
PASS  denied:  /usr/sbin/useradd backdoor
PASS  denied:  /usr/bin/apt-get install -y netcat-openbsd
PASS  denied:  /usr/bin/vi /etc/sudoers
```

`apt-get install` is blocked on purpose. Patching updates what is already installed; installing new software is a different change and needs its own approval.

## Every privileged action leaves a record

- Allowed and denied commands go to the account's own log, [`/var/log/sudo-patchadmin.log`](evidence/sudo-patchadmin.log).
- Denied commands also reach `/var/log/auth.log` as `patchadmin : command not allowed` ([sample](evidence/auth-log-patchadmin.txt)), and Wazuh reads that file.
- The first version of the sudoers file asked for a password on denied commands. That was logged as "a password is required", which says nothing about misuse. I changed it to `!authenticate` so a denied command is logged as "command not allowed". The top of `sudo-patchadmin.log` still shows the first run in the old format.

### Wazuh rule
[`../wazuh-siem/rules/local_rules.xml`](../wazuh-siem/rules/local_rules.xml) rule **100601** (level 10, MITRE T1548.003 and T1078.003) fires when `patchadmin` tries a command outside its allowed list. Its test case is a real line from this VM's `auth.log` ([`100601_patchadmin_command_not_allowed.log`](../wazuh-siem/tests/cases/100601_patchadmin_command_not_allowed.log)), and it runs through `wazuh-logtest` in CI together with the other rules.

## Automatic security updates

[`scripts/enable-auto-security-updates.sh`](scripts/enable-auto-security-updates.sh) installs [`config/52unattended-upgrades-security`](config/52unattended-upgrades-security): only the `-security` origins are applied automatically, with **no automatic reboot**, since a reboot belongs in a planned window. The dry run confirmed the allowed origins and that nothing was left to install ([output](evidence/auto-security-updates.txt)).

## Run it yourself

```bash
multipass launch 22.04 --name vuln-lab --cpus 2 --memory 2G --disk 10G \
  --cloud-init config/cloud-init.yaml           # cloud-init keeps the image unpatched
multipass transfer -r . vuln-lab:/home/ubuntu/vuln-patching
multipass shell vuln-lab
cd ~/vuln-patching
sudo ./scripts/scan.sh before                   # installs Trivy if missing, writes ~/evidence/trivy-before.json
python3 scripts/summarize.py ~/evidence/trivy-before.json
sudo ./scripts/setup-patchadmin.sh
./scripts/check-least-privilege.sh              # must print 5x PASS
./scripts/patch.sh                              # runs apt as patchadmin
sudo -u patchadmin -- sudo -n /usr/sbin/reboot
# after the reboot: confirm `uname -r` is the new kernel, purge the old kernel packages, then
sudo ./scripts/scan.sh after
python3 scripts/summarize.py ~/evidence/trivy-before.json ~/evidence/trivy-after.json
sudo ./scripts/enable-auto-security-updates.sh
multipass delete --purge vuln-lab              # clean up
```

The raw Trivy JSON files (52–68 MB) are not committed. The summary and the other evidence files are.

## Limits

- One VM, one patch cycle, run by one person. There was no change ticket, no maintenance window, and no second reviewer. In a company those come first.
- Trivy only checks installed package versions. It does not check configuration (Lynis or CIS benchmarks would), and it does not show whether a vulnerable package can actually be reached.
- No Windows Server. Patching Windows needs WSUS or Intune, which is not covered here.
