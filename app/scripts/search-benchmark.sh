#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
else
  unset DEVELOPER_DIR
fi
export AVEDO_SEARCH_BENCHMARK=1
exec swift test --package-path "$root" --filter GlobalSearchBenchmarkTests
