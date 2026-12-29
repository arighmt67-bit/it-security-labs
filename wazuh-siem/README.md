# Wazuh rules and decoders

Custom detection rules for Wazuh 4.x, written and tested in a home lab.

## Rules

| ID | Level | Fires on | MITRE ATT&CK |
| --- | --- | --- | --- |
| 100101 | 8 | `sudo` log line "is not in the sudoers file" | T1548.003 |
| 100102 | 12 | 100101 three times in 60 s from the same user | T1548.003, T1110 |
| 100201 | 10 | `curl`/`wget` writing into `/tmp`, `/dev/shm` or `/private/tmp` | T1105, T1059.004 |
| 100301 | 11 | Syscheck (FIM) change under LaunchAgents/LaunchDaemons or `/etc/cron` | T1543.001, T1053.003 |
| 100401 | 9 | USB mass storage attached | T1052.001 |
| 100501 | 5 | Any line decoded as `cloudflare_waf` | - |
| 100502 | 10 | Cloudflare WAF line with `action=block` | T1190 |

Decoders (`decoders/local_decoders.xml`):
- `cloudflare_waf`: parses `[CLOUDFLARE_WAF] client_ip=... method=... uri=... action=... rule_id=...`. This is a custom
  line format, not Cloudflare's native log format; you need something (e.g. a Logpush consumer) that writes it.
- `endpoint_zerotrust`: parses `[ZEROTRUST_AUDIT] ...` lines.

## Testing

`tests/cases/` holds one sample log file per rule. The file name starts with the rule ID that should fire.

```bash
./tests/run_logtest.sh
```

The script starts a throwaway `wazuh/wazuh-manager:4.14.12` container with the rules and decoders mounted,
waits for `wazuh-analysisd`, pipes each case into `wazuh-logtest`, and fails if the last matched rule
is not the expected one. CI runs the same script.

Local result (Wazuh 4.14.12, 29 Dec 2026):

```text
PASS  100101_sudo_not_in_sudoers -> rule 100101
PASS  100102_sudo_repeated_3x -> rule 100102
PASS  100201_curl_to_tmp -> rule 100201
PASS  100401_usb_storage -> rule 100401
PASS  100501_cloudflare_waf_log -> rule 100501
PASS  100502_cloudflare_waf_block -> rule 100502
----
6 passed, 0 failed
```

Rule 100301 has no test case: it needs a real syscheck event, which `wazuh-logtest` cannot produce from a plain log line.

`simulation/simulate_attack.sh` writes the same kinds of lines to the local syslog with `logger`, for use on
a host that has a Wazuh agent. It does not download or run anything.

## Active response

`active-response/host-isolation.sh add|delete [manager_ip]` blocks all traffic except to the Wazuh manager on
1514/1515 (pf on macOS, iptables on Linux), and `delete` reverts it. It is **not** wired into `ossec.conf`
in this repo and has not been tested on a real agent. Note that `delete` on Linux flushes all iptables rules,
so do not run it on a host with its own firewall config.

## What is not here

- No docker-compose stack. Use the official [wazuh-docker](https://github.com/wazuh/wazuh-docker) single-node
  setup if you want the dashboard; mount `rules/` and `decoders/` the same way the test script does.
