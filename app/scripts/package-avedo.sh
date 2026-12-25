#!/bin/zsh
set -euo pipefail
setopt null_glob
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
# Спайк S1: отдельный bundle id для тестовой сборки, чтобы Sparkle не писал
# настройки в домен настоящего приложения.
identifier="${AVEDO_BUNDLE_ID:-com.avedo.mac}"
if [[ -n "${AVEDO_BUNDLE_ID:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $identifier" "$app/Contents/Info.plist"
fi
keychain="${AVEDO_SIGN_KEYCHAIN:-}"
sign_args=()
if [[ -n "$identity" ]]; then
  sign_args=(--sign "$identity")
  if [[ -n "$keychain" ]]; then
    sign_args+=(--keychain "$keychain")
  fi
else
  sign_args=(--sign -)
fi
# Спайк S1: Sparkle.framework встраивается вручную — swift build не собирает
# .app. Фреймворк кладётся в Contents/Frameworks, к бинарнику добавляется
# rpath, вложенные XPC-сервисы, Autoupdate и Updater.app подписываются изнутри
# наружу, затем сам фреймворк и только потом приложение.
sparkle_framework=""
for candidate in "$root"/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-*/Sparkle.framework; do
  if [[ -d "$candidate" ]]; then
    sparkle_framework="$candidate"
    break
  fi
done
if [[ -n "$sparkle_framework" ]]; then
  mkdir -p "$app/Contents/Frameworks"
  ditto "$sparkle_framework" "$app/Contents/Frameworks/Sparkle.framework"
  framework="$app/Contents/Frameworks/Sparkle.framework"
  if ! otool -l "$app/Contents/MacOS/Avedo" | grep -q '@executable_path/../Frameworks'; then
    /usr/bin/install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Avedo"
  fi
  # Версия A/B фреймворка берётся из ссылки Current: при обновлении Sparkle
  # буква версии может смениться.
  framework_version="$(readlink "$framework/Versions/Current")"
  framework_content="$framework/Versions/$framework_version"
  # Вложенные компоненты сохраняют свои entitlements и флаги (hardened runtime).
  for xpc in "$framework_content"/XPCServices/*.xpc; do
    codesign --force --preserve-metadata=entitlements,flags "${sign_args[@]}" "$xpc"
  done
  codesign --force --preserve-metadata=entitlements,flags "${sign_args[@]}" "$framework_content/Autoupdate"
  codesign --force --preserve-metadata=entitlements,flags "${sign_args[@]}" "$framework_content/Updater.app"
  codesign --force "${sign_args[@]}" "$framework"
fi
codesign --force "${sign_args[@]}" --identifier "$identifier" "$app"
codesign --verify --deep --strict "$app"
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
