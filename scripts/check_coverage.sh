#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MIN_COVERAGE="${MIN_COVERAGE:-85.0}"

cd "$PROJECT_DIR"
echo "==> Running Swift tests with code coverage..."
swift test --enable-code-coverage

CODECOV_JSON="$(swift test --show-codecov-path)"
if [[ ! -f "$CODECOV_JSON" ]]; then
    echo "Error: Code coverage JSON not found at $CODECOV_JSON" >&2
    exit 1
fi

python3 - "$CODECOV_JSON" "$MIN_COVERAGE" <<'PY'
import json
import sys

codecov_path = sys.argv[1]
min_coverage = float(sys.argv[2])

with open(codecov_path, "r", encoding="utf-8") as f:
    data = json.load(f)

files = data["data"][0]["files"]
tot_lines = 0
tot_covered = 0
tot_funcs = 0
tot_funcs_covered = 0

print("\n==> BoshiamyCore Code Coverage Report:")
print(f"{'File':48s} {'Lines':>16s} {'Functions':>16s}")
print("-" * 82)

for entry in sorted(files, key=lambda x: x["filename"]):
    fn = entry["filename"]
    if "/Sources/BoshiamyCore/" not in fn:
        continue
    summary = entry["summary"]
    lc = summary["lines"]["covered"]
    lt = summary["lines"]["count"]
    lp = summary["lines"]["percent"]
    fc = summary["functions"]["covered"]
    ft = summary["functions"]["count"]
    fp = summary["functions"]["percent"]

    tot_lines += lt
    tot_covered += lc
    tot_funcs += ft
    tot_funcs_covered += fc

    short = fn.split("/Sources/")[-1]
    print(f"{short:48s} {lc:4d}/{lt:<4d} ({lp:5.1f}%) {fc:3d}/{ft:<3d} ({fp:5.1f}%)")

overall_line_pct = (tot_covered / tot_lines * 100.0) if tot_lines > 0 else 0.0
overall_func_pct = (tot_funcs_covered / tot_funcs * 100.0) if tot_funcs > 0 else 0.0

print("-" * 82)
print(f"{'TOTAL (BoshiamyCore)':48s} {tot_covered:4d}/{tot_lines:<4d} ({overall_line_pct:5.1f}%) {tot_funcs_covered:3d}/{tot_funcs:<3d} ({overall_func_pct:5.1f}%)")
print(f"\nMinimum required line coverage: {min_coverage:.1f}%")

if overall_line_pct < min_coverage:
    print(f"FAIL: Line coverage {overall_line_pct:.1f}% is below threshold {min_coverage:.1f}%", file=sys.stderr)
    sys.exit(1)

print(f"PASS: Line coverage {overall_line_pct:.1f}% meets threshold (>= {min_coverage:.1f}%).")
PY
