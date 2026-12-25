#!/usr/bin/env bash
set -euo pipefail
FILE="$1"

python3 - "$FILE" <<'PY'
import sys
from collections import Counter
from datetime import datetime

path = sys.argv[1]
rows = []
with open(path) as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        ts_str, code = line.split()
        dt = datetime.strptime(ts_str, "%Y-%m-%dT%H:%M:%S.%fZ")
        rows.append((ts_str, dt, code))

total = len(rows)
counts = Counter(code for _, _, code in rows)
non200 = [(ts, dt, c) for ts, dt, c in rows if c != "200"]

print(f"File: {path}")
print(f"Total requests: {total}")
print("Counts per HTTP code:")
for code in sorted(counts):
    print(f"  {code}: {counts[code]}")
print(f"Non-200 count: {len(non200)}")

if non200:
    print(f"First non-200: {non200[0][0]} ({non200[0][2]})")
    print(f"Last non-200:  {non200[-1][0]} ({non200[-1][2]})")
else:
    print("First non-200: none")
    print("Last non-200:  none")

best = []
cur = []
for row in rows:
    if row[2] != "200":
        cur.append(row)
        if len(cur) > len(best):
            best = list(cur)
    else:
        cur = []

if best:
    dur = (best[-1][1] - best[0][1]).total_seconds() + 0.5
    print(f"Longest consecutive non-200 run: {len(best)} requests ({best[0][0]} to {best[-1][0]}), duration: {dur:.3f} s")
else:
    print("Longest consecutive non-200 run: 0 requests, duration: 0.000 s")

print("Note: resolution is ~0.5 s plus curl overhead; measures only what an external client sees through the Route.")
PY
