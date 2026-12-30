#!/usr/bin/env python3
"""Summarise Trivy JSON reports: counts per severity, how many have a fix, top findings.

Usage:
  summarize.py trivy-before.json                     # one report
  summarize.py trivy-before.json trivy-after.json    # before/after comparison (markdown)
"""
import json
import sys
from collections import Counter

SEVERITIES = ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"]


def load(path):
    with open(path) as f:
        data = json.load(f)
    vulns = []
    for result in data.get("Results") or []:
        for v in result.get("Vulnerabilities") or []:
            vulns.append(v)
    # Same CVE can appear once per binary package built from one source; count unique (CVE, package).
    unique = {(v["VulnerabilityID"], v["PkgName"]): v for v in vulns}
    return list(unique.values())


def stats(vulns):
    by_sev = Counter(v.get("Severity", "UNKNOWN") for v in vulns)
    fixable = Counter(v.get("Severity", "UNKNOWN") for v in vulns if v.get("FixedVersion"))
    return by_sev, fixable


def table(rows):
    out = ["| Severity | " + " | ".join(h for h, _ in rows) + " |",
           "| --- | " + " | ".join("---:" for _ in rows) + " |"]
    for s in SEVERITIES:
        out.append(f"| {s} | " + " | ".join(str(c.get(s, 0)) for _, c in rows) + " |")
    out.append("| **Total** | " + " | ".join(f"**{sum(c.values())}**" for _, c in rows) + " |")
    return "\n".join(out)


def top(vulns, n=10):
    order = {s: i for i, s in enumerate(SEVERITIES)}
    vulns = sorted(vulns, key=lambda v: (order.get(v.get("Severity"), 9), not v.get("FixedVersion"), v["PkgName"]))
    lines = ["| CVE | Package | Installed | Fixed in | Severity |", "| --- | --- | --- | --- | --- |"]
    for v in vulns[:n]:
        lines.append(f"| {v['VulnerabilityID']} | {v['PkgName']} | {v.get('InstalledVersion','')} | "
                     f"{v.get('FixedVersion') or '(no fix yet)'} | {v.get('Severity')} |")
    return "\n".join(lines)


def is_kernel(v):
    return v["PkgName"].startswith(("linux-", "linux-image", "linux-headers", "linux-modules"))


def split_line(label, vs):
    k = [v for v in vs if is_kernel(v)]
    o = [v for v in vs if not is_kernel(v)]
    ch = lambda xs: sum(1 for v in xs if v.get("Severity") in ("CRITICAL", "HIGH"))
    chf = lambda xs: sum(1 for v in xs if v.get("Severity") in ("CRITICAL", "HIGH") and v.get("FixedVersion"))
    return (f"| {label} | {ch(o)} | {chf(o)} | {ch(k)} | {chf(k)} | "
            f"{len({v['PkgName'] for v in k})} |")


def main(paths):
    if len(paths) == 1:
        vulns = load(paths[0])
        by_sev, fixable = stats(vulns)
        print(table([("Findings", by_sev), ("With a fix", fixable)]))
        print(f"\nUnique CVE IDs: {len({v['VulnerabilityID'] for v in vulns})} across "
              f"{len({v['PkgName'] for v in vulns})} packages")
        print()
        print(top(vulns))
        return
    before, after = load(paths[0]), load(paths[1])
    b_sev, b_fix = stats(before)
    a_sev, a_fix = stats(after)
    print(table([("Before", b_sev), ("Before, fixable", b_fix), ("After", a_sev), ("After, fixable", a_fix)]))
    for label, vs in (("Before", before), ("After", after)):
        print(f"\n{label}: {len({v['VulnerabilityID'] for v in vs})} unique CVE IDs across "
              f"{len({v['PkgName'] for v in vs})} packages")
    print("\nCRITICAL+HIGH split (kernel packages carry Ubuntu's long list of not-yet-fixed kernel CVEs):\n")
    print("| Scan | Non-kernel C+H | Non-kernel C+H fixable | Kernel C+H | Kernel C+H fixable | Kernel pkgs |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    print(split_line("Before", before))
    print(split_line("After", after))
    print()
    print("Remaining CRITICAL/HIGH after patching:")
    print()
    remaining = [v for v in after if v.get("Severity") in ("CRITICAL", "HIGH")]
    print(top(remaining, 20) if remaining else "None.")


if __name__ == "__main__":
    if not 1 <= len(sys.argv[1:]) <= 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
