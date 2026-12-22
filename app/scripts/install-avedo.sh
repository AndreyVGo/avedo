#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
support="$HOME/Library/Application Support/Avedo"
store="${AVEDO_STORE_DIR:-$support/Store}"
install_dir="${AVEDO_INSTALL_DIR:-/Applications}"
dest="$install_dir/Avedo.app"

"$root/scripts/package-avedo.sh"
built="$root/.build/Avedo.app"
if [[ ! -d "$install_dir" ]]; then
  mkdir -p "$install_dir"
fi
if [[ ! -w "$install_dir" ]]; then
  echo "Нет права записать в $install_dir. Установка остановлена, окно не открыто." >&2
  exit 1
fi
rm -rf "$dest"
ditto "$built" "$dest"

mkdir -p "$store"
if [[ -z "${AVEDO_STORE_DIR:-}" ]]; then
  mkdir -p "$support"
  printf '%s\n' "$store" > "$support/store-path"
  echo "указатель: $support/store-path"
fi
echo "$dest"
echo "данные: $store"
