#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
"$root/scripts/package-avedo.sh"
if [[ -n "${AVEDO_STORE_DIR:-}" ]]; then
  open "$root/.build/Avedo.app" --args --store "$AVEDO_STORE_DIR" "$@"
else
  open "$root/.build/Avedo.app" --args "$@"
fi
