| Severity | Before | Before, fixable | After | After, fixable |
| --- | ---: | ---: | ---: | ---: |
| CRITICAL | 159 | 75 | 84 | 0 |
| HIGH | 2676 | 723 | 1953 | 0 |
| MEDIUM | 4481 | 1060 | 3421 | 0 |
| LOW | 5401 | 1308 | 4093 | 0 |
| UNKNOWN | 0 | 0 | 0 | 0 |
| **Total** | **12717** | **3166** | **9551** | **0** |

Before: 4275 unique CVE IDs across 143 packages

After: 3215 unique CVE IDs across 120 packages

CRITICAL+HIGH split (kernel packages carry Ubuntu's long list of not-yet-fixed kernel CVEs):

| Scan | Non-kernel C+H | Non-kernel C+H fixable | Kernel C+H | Kernel C+H fixable | Kernel pkgs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before | 0 | 0 | 2835 | 798 | 3 |
| After | 0 | 0 | 2037 | 0 | 3 |

Remaining CRITICAL/HIGH after patching:

| CVE | Package | Installed | Fixed in | Severity |
| --- | --- | --- | --- | --- |
| CVE-2023-53867 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2024-50286 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2025-37777 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-139113 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143136 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143137 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143201 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143234 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143346 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-143490 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-145924 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-146177 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-146271 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-157425 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-157469 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-63825 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-68426 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-72399 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-74345 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
| CVE-2026-89530 | linux-headers-5.15.0-217 | 5.15.0-217.227 | (no fix yet) | CRITICAL |
