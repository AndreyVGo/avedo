#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
"$root/scripts/package-avedo.sh"
app="$root/.build/Avedo.app"
version="${AVEDO_VERSION:-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")}"
arch="${AVEDO_ARCH:-arm64}"
top="$(cd "$root/../.." && pwd)"
release_dir="${AVEDO_RELEASE_DIR:-$top/avedo-release}"
out="${1:-$release_dir/Avedo-${version}-macOS-${arch}.dmg}"
stage="$(mktemp -d "${TMPDIR:-/tmp}/avedo-dmg.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Avedo.app"
ln -s /Applications "$stage/Applications"
mkdir -p "$(dirname "$out")"
rm -f "$out"
hdiutil create -volname "Avedo" -srcfolder "$stage" -ov -format UDZO "$out" >/dev/null
echo "$out"
