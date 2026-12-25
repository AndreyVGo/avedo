#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# Условия выпуска проверяются до сборки: проваленная сборка не должна оставлять
# полупустой пакет в .build.
identity="${AVEDO_SIGN_IDENTITY:-}"
release="${AVEDO_RELEASE:-0}"
if [[ "$release" == "1" && ( -z "$identity" || "$identity" == "-" ) ]]; then
  echo "AVEDO_RELEASE=1 требует AVEDO_SIGN_IDENTITY: сборка для выпуска не подписывается ad-hoc." >&2
  echo "Укажите долгоживущий сертификат; см. README, раздел «Подпись релиза»." >&2
  exit 1
fi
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
# Переопределение версии только для проверочной сборки: Info.plist в репозитории
# меняется вместе с CHANGELOG и README при выпуске, а не скриптом.
if [[ -n "${AVEDO_VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $AVEDO_VERSION" "$app/Contents/Info.plist"
fi
if [[ -n "${AVEDO_BUILD:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $AVEDO_BUILD" "$app/Contents/Info.plist"
fi
# Копия бинарника не включает Info.plist в подпись. Без этого macOS убивает пакет: Code Signature Invalid.
# Подпись по умолчанию ad-hoc. Свой сертификат — только если явно заданы
# AVEDO_SIGN_IDENTITY и (при необходимости) AVEDO_SIGN_KEYCHAIN.
# AVEDO_RELEASE=1 — сборка для выпуска: ad-hoc не допускается, нужен
# долгоживущий сертификат, иначе designated requirement меняется на каждом
# билде и macOS сбрасывает выданные приложению доступы.
identifier="com.avedo.mac"
keychain="${AVEDO_SIGN_KEYCHAIN:-}"
if [[ -n "$identity" && -n "$keychain" ]]; then
  codesign --force --sign "$identity" --keychain "$keychain" --identifier "$identifier" "$app"
elif [[ -n "$identity" ]]; then
  codesign --force --sign "$identity" --identifier "$identifier" "$app"
else
  codesign --force --sign - --identifier "$identifier" "$app"
fi
codesign --verify --strict "$app"
# DR (designated requirement) — то, по чему macOS узнаёт приложение при
# обновлении и сохраняет выданные доступы. Печатаем всегда, чтобы изменение
# DR было видно сразу.
dr="$(codesign -d -r- "$app" 2>&1 | sed -n 's/^[# ]*designated => //p')"
if [[ -z "$dr" ]]; then
  echo "не удалось прочитать designated requirement" >&2
  exit 1
fi
if [[ "$release" == "1" ]]; then
  if [[ "$dr" == cdhash* ]]; then
    echo "DR выпуска опирается на cdhash: подпись ad-hoc или нестабильна." >&2
    echo "DR: $dr" >&2
    exit 1
  fi
  case "$dr" in
    'identifier "'"$identifier"'"'*) ;;
    *)
      echo "DR выпуска не содержит identifier \"$identifier\"." >&2
      echo "DR: $dr" >&2
      exit 1
      ;;
  esac
fi
echo "DR: $dr"
if [[ -e "$app/data" || -e "$app/Contents/Resources/data" ]]; then
  echo "пакет содержит data/" >&2
  exit 1
fi
