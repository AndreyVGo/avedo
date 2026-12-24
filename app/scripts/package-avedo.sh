#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
swift build --package-path "$root"
bin="$(swift build --package-path "$root" --show-bin-path)/Desk"
app="$root/.build/Avedo.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/Avedo"
cp "$root/Support/Info.plist" "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp "$root/Support/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
if [[ -d "$root/Support/Localization" ]]; then
  cp -R "$root/Support/Localization/." "$app/Contents/Resources/"
fi
# Копия бинарника не включает Info.plist в подпись. Без этого macOS убивает пакет: Code Signature Invalid.
# Подпись по умолчанию ad-hoc. Свой сертификат — только если явно заданы
# AVEDO_SIGN_IDENTITY и (при необходимости) AVEDO_SIGN_KEYCHAIN.
identifier="com.avedo.mac"
identity="${AVEDO_SIGN_IDENTITY:-}"
keychain="${AVEDO_SIGN_KEYCHAIN:-}"
if [[ -n "$identity" && -n "$keychain" ]]; then
  codesign --force --sign "$identity" --keychain "$keychain" --identifier "$identifier" "$app"
elif [[ -n "$identity" ]]; then
  codesign --force --sign "$identity" --identifier "$identifier" "$app"
else
  codesign --force --sign - --identifier "$identifier" "$app"
fi
if [[ -e "$app/data" || -e "$app/Contents/Resources/data" ]]; then
  echo "пакет содержит data/" >&2
  exit 1
fi
