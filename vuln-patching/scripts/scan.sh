#!/usr/bin/env bash
# Scan the OS packages of this machine with Trivy and save JSON + a summary.
# Usage (inside the VM, as a user with sudo): sudo ./scan.sh <label>
set -euo pipefail

LABEL="${1:?usage: scan.sh <label>}"
OUT_DIR="${OUT_DIR:-/home/ubuntu/evidence}"
TRIVY_VERSION="${TRIVY_VERSION:-0.77.0}"
mkdir -p "$OUT_DIR"

if ! command -v trivy >/dev/null 2>&1; then
  case "$(uname -m)" in
    aarch64) arch=ARM64 ;;
    x86_64) arch=64bit ;;
    *) echo "unsupported arch $(uname -m)"; exit 1 ;;
  esac
  url="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-${arch}.tar.gz"
  echo "Installing Trivy ${TRIVY_VERSION} from ${url}"
  curl -sSfL "$url" | tar xz -C /usr/local/bin trivy
fi

# Only OS packages: this lab is about patching the server, not application code.
trivy rootfs / \
  --scanners vuln \
  --pkg-types os \
  --skip-dirs /proc --skip-dirs /sys --skip-dirs /home/ubuntu/evidence \
  --format json \
  --output "$OUT_DIR/trivy-${LABEL}.json" \
  --quiet

dpkg-query -W -f='${Package} ${Version}\n' > "$OUT_DIR/packages-${LABEL}.txt"
uname -r > "$OUT_DIR/kernel-${LABEL}.txt"
echo "Saved $OUT_DIR/trivy-${LABEL}.json"
