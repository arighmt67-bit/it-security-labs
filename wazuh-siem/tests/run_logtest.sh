#!/usr/bin/env bash
# Feed every tests/cases/<expected_rule_id>_<name>.log into wazuh-logtest
# and check that the LAST rule that fires is the expected one.
#
# Usage:
#   ./tests/run_logtest.sh                      # starts a throwaway wazuh-manager container
#   WAZUH_CONTAINER=wl ./tests/run_logtest.sh   # reuse a running container that already has the rules mounted
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
IMAGE="${WAZUH_IMAGE:-wazuh/wazuh-manager:4.14.12}"
CONTAINER="${WAZUH_CONTAINER:-}"
STARTED=0

cleanup() {
  if [ "$STARTED" = 1 ]; then
    docker stop "$CONTAINER" >/dev/null 2>&1 || true   # started with --rm, so stop also removes it
  fi
}
trap cleanup EXIT

if [ -z "$CONTAINER" ]; then
  CONTAINER="wazuh-logtest-$$"
  echo "Starting $IMAGE as $CONTAINER ..."
  docker run -d --rm --name "$CONTAINER" \
    -v "$ROOT/rules/local_rules.xml:/var/ossec/etc/rules/local_rules.xml:ro" \
    -v "$ROOT/decoders/local_decoders.xml:/var/ossec/etc/decoders/local_decoder.xml:ro" \
    "$IMAGE" >/dev/null
  STARTED=1
fi

echo "Waiting for wazuh-analysisd ..."
for _ in $(seq 1 60); do
  status="$(docker exec "$CONTAINER" /var/ossec/bin/wazuh-control status 2>/dev/null || true)"
  if grep -q "wazuh-analysisd is running" <<<"$status"; then
    break
  fi
  sleep 3
done
if ! grep -q "wazuh-analysisd is running" <<<"$status"; then
  echo "wazuh-analysisd did not start. Last log lines:"
  docker exec "$CONTAINER" tail -n 30 /var/ossec/logs/ossec.log || true
  exit 1
fi

pass=0; fail=0
for f in "$HERE"/cases/*.log; do
  name="$(basename "$f" .log)"
  expected="${name%%_*}"
  out="$(docker exec -i "$CONTAINER" /var/ossec/bin/wazuh-logtest < "$f" 2>&1 || true)"
  got="$(printf '%s\n' "$out" | awk '/Phase 3/{p=1;next} p && /id: /{gsub(/[^0-9]/,"",$2); print $2; p=0}' | tail -n 1)"
  if [ "$got" = "$expected" ]; then
    echo "PASS  $name -> rule $got"
    pass=$((pass+1))
  else
    echo "FAIL  $name -> expected $expected, got '${got:-none}'"
    printf '%s\n' "$out" | tail -n 20
    fail=$((fail+1))
  fi
done

echo "----"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
