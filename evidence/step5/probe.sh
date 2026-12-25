#!/usr/bin/env bash
set -u
NAME="$1"
DURATION="$2"
HOST=$(oc get route hello -o jsonpath='{.spec.host}')
OUT="evidence/step5/${NAME}.log"
: > "$OUT"
END=$(( $(date +%s) + DURATION ))
while [ "$(date +%s)" -lt "$END" ]; do
  TS=$(date -u +%FT%T.%3NZ)
  CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 "https://$HOST/")
  echo "$TS $CODE" >> "$OUT"
  sleep 0.5
done
