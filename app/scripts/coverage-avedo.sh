#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
else
  unset DEVELOPER_DIR
fi

run_tests=1
output=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-run)
      run_tests=0
      shift
      ;;
    --output)
      output="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: app/scripts/coverage-avedo.sh [--no-run] [--output FILE]"
      echo "Runs swift test with code coverage and prints line/function/region coverage by layer."
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

if (( run_tests )); then
  swift test --package-path "$root" --no-parallel --enable-code-coverage
fi

profdata="$(find "$root/.build" -name default.profdata -path '*codecov*' -print -quit)"
if [[ -z "$profdata" ]]; then
  echo "Coverage data not found; run without --no-run first." >&2
  exit 1
fi

bins=()
for name in AvedoCoreTests AvedoDataTests AvedoTests; do
  bin="$(find "$root/.build" -type f -path "*/${name}.xctest/Contents/MacOS/${name}" -print -quit)"
  if [[ -z "$bin" ]]; then
    echo "Test binary not found: $name" >&2
    exit 1
  fi
  bins+=("$bin")
done

report="$(mktemp)"
trap 'rm -f "$report"' EXIT
xcrun llvm-cov report "${bins[1]}" \
  -object "${bins[2]}" \
  -object "${bins[3]}" \
  -instr-profile="$profdata" \
  --ignore-filename-regex='(/usr/|\.build|Tests)' > "$report"

python3 - "$report" "$output" <<'PY'
import collections
import sys

report_path, output_path = sys.argv[1], sys.argv[2]
groups = collections.defaultdict(lambda: [0, 0, 0, 0, 0, 0])
total = None

for line in open(report_path, encoding="utf-8"):
    toks = line.split()
    if len(toks) < 13 or toks[0] in ("Filename",) or toks[0].startswith("---"):
        continue
    path = " ".join(toks[:-12])
    vals = toks[-12:]
    try:
        regions, missed_regions = int(vals[0]), int(vals[1])
        functions, missed_functions = int(vals[3]), int(vals[4])
        lines, missed_lines = int(vals[6]), int(vals[7])
    except ValueError:
        continue
    if path == "TOTAL":
        total = (lines, missed_lines, functions, missed_functions, regions, missed_regions)
        continue
    layer = path.split("/")[0]
    if layer not in ("Avedo", "AvedoCore", "AvedoData"):
        continue
    bucket = groups[layer]
    bucket[0] += lines
    bucket[1] += missed_lines
    bucket[2] += functions
    bucket[3] += missed_functions
    bucket[4] += regions
    bucket[5] += missed_regions

def pct(total_count, missed_count):
    if not total_count:
        return "-"
    return f"{(total_count - missed_count) / total_count * 100:.2f}%"

def cell(total_count, missed_count):
    if not total_count:
        return "-"
    return f"{pct(total_count, missed_count)} ({total_count - missed_count}/{total_count})"

order = ["AvedoCore", "AvedoData", "Avedo"]
rows = []
for layer in order:
    if layer in groups:
        l, ml, f, mf, r, mr = groups[layer]
        rows.append(f"| {layer} | {cell(l, ml)} | {cell(f, mf)} | {cell(r, mr)} |")
if total:
    l, ml, f, mf, r, mr = total
    rows.append(f"| **Всего** | **{cell(l, ml)}** | **{cell(f, mf)}** | **{cell(r, mr)}** |")

text = "\n".join([
    "| Слой | Строки | Функции | Регионы |",
    "|---|---:|---:|---:|",
    *rows,
    "",
])
if output_path:
    open(output_path, "w", encoding="utf-8").write(text)
sys.stdout.write(text)
PY

if [[ -n "$output" ]]; then
  echo "Saved: $output"
fi
