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
bin="$(swift build --package-path "$root" --show-bin-path)/Avedo"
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
# SwiftPM не запускает штатный процессор App Intents, поэтому метаданные для
# Shortcuts/Siri генерируются здесь. Без Metadata.appintents система не увидит
# интент «Найти в Avedo». Процессор живёт в toolchain Xcode (не в CLT).
developer="${DEVELOPER_DIR:-}"
if [[ -z "$developer" ]]; then
  selected="$(xcode-select -p 2>/dev/null || true)"
  if [[ "$selected" == */Xcode.app/Contents/Developer ]]; then
    developer="$selected"
  elif [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
    developer=/Applications/Xcode.app/Contents/Developer
  fi
fi
appintents_processor="$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/appintentsmetadataprocessor"
if [[ -n "$developer" && -x "$appintents_processor" ]]; then
  work="$(mktemp -d "${TMPDIR:-/tmp}/avedo-appintents.XXXXXX")"
  find "$root/Sources/Avedo" -name "*.swift" -type f > "$work/sources.txt"
  find "$root/.build/out/Intermediates.noindex" -path "*Avedo-p.build*" -name "*.swiftconstvalues" -type f > "$work/constvals.txt" 2>/dev/null || true
  if [[ ! -s "$work/constvals.txt" ]]; then
    find "$root/.build" -name "*.swiftconstvalues" -type f > "$work/constvals.txt" 2>/dev/null || true
  fi
  : > "$work/deps.txt"
  sdk_root="$(DEVELOPER_DIR="$developer" xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
  deployment="$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$app/Contents/Info.plist")"
  xcode_version="$(/usr/libexec/PlistBuddy -c "Print :DTXcodeBuild" "$developer/../Info.plist" 2>/dev/null || echo unknown)"
  if [[ -n "$sdk_root" ]]; then
    if ! "$appintents_processor" \
      --output "$app/Contents/Resources" \
      --toolchain-dir "$developer/Toolchains/XcodeDefault.xctoolchain" \
      --module-name Avedo \
      --sdk-root "$sdk_root" \
      --xcode-version "$xcode_version" \
      --platform-family macos \
      --deployment-target "$deployment" \
      --target-triple "arm64-apple-macos$deployment" \
      --source-file-list "$work/sources.txt" \
      --swift-const-vals-list "$work/constvals.txt" \
      --metadata-file-list "$work/deps.txt"; then
      echo "Внимание: не удалось собрать Metadata.appintents для App Intents." >&2
    fi
  else
    echo "Внимание: SDK Xcode не найден; Metadata.appintents не создан." >&2
  fi
  rm -rf "$work"
else
  echo "Внимание: appintentsmetadataprocessor не найден (нужен Xcode); Metadata.appintents не создан." >&2
fi
if [[ ! -e "$app/Contents/Resources/Metadata.appintents/extract.actionsdata" ]]; then
  echo "Внимание: Shortcuts и Siri не увидят «Найти в Avedo» без Metadata.appintents." >&2
  if [[ "$release" == "1" ]]; then
    echo "Для AVEDO_RELEASE=1 нужны метаданные App Intents: установите Xcode и повторите сборку." >&2
    exit 1
  fi
fi
# MCP-helper: современный avedo-mcp собирается отдельным SwiftPM-пакетом
# (Swift 6.2.3+, macOS 15+), совместимый avedo-mcp-legacy — пакетом на
# Swift 6.0+ и macOS 13+. Оба кладутся в Contents/Helpers. Основной app
# остаётся на macOS 13. Без подходящего тулчейна dev-сборка предупреждает и
# собирает что может; релиз без любого из helper запрещён.
repo_root="$(cd "$root/.." && pwd)"
if [[ -n "$developer" && -x "$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift" ]]; then
  helper_swift=(env "DEVELOPER_DIR=$developer" "$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift")
else
  helper_swift=(swift)
fi
build_helper() {
  local name="$1"
  local src="$2"
  local dest="$3"
  local requirement="$4"
  [[ -d "$src" ]] || return 1
  local log
  log="$(mktemp -d "${TMPDIR:-/tmp}/avedo-mcp-build.XXXXXX")"
  if "${helper_swift[@]}" build --package-path "$src" -c release >"$log/build.log" 2>&1; then
    local bin="$src/.build/release/$name"
    if [[ -x "$bin" ]]; then
      mkdir -p "$app/Contents/Helpers"
      cp "$bin" "$dest"
      chmod 755 "$dest"
      rm -rf "$log"
      return 0
    fi
  fi
  echo "Внимание: не удалось собрать helper $name ($requirement)." >&2
  tail -n 20 "$log/build.log" >&2 || true
  rm -rf "$log"
  return 1
}
modern_src="$repo_root/mcp/modern"
modern_dest="$app/Contents/Helpers/avedo-mcp"
modern_built=0
if build_helper avedo-mcp "$modern_src" "$modern_dest" "нужен Swift 6.2.3+ и Xcode"; then
  modern_built=1
fi
legacy_src="$repo_root/mcp/legacy"
legacy_dest="$app/Contents/Helpers/avedo-mcp-legacy"
legacy_built=0
if build_helper avedo-mcp-legacy "$legacy_src" "$legacy_dest" "нужен Swift 6.0+"; then
  legacy_built=1
fi
if [[ "$modern_built" != "1" ]]; then
  echo "Внимание: helper avedo-mcp не собран; современный MCP-вариант в этой сборке недоступен." >&2
fi
if [[ "$legacy_built" != "1" ]]; then
  echo "Внимание: helper avedo-mcp-legacy не собран; совместимый MCP-вариант в этой сборке недоступен." >&2
fi
if [[ "$release" == "1" && ( "$modern_built" != "1" || "$legacy_built" != "1" ) ]]; then
  echo "Для AVEDO_RELEASE=1 нужны оба helper: собранный avedo-mcp (mcp/modern) и avedo-mcp-legacy (mcp/legacy)." >&2
  exit 1
fi
# Копия бинарника не включает Info.plist в подпись. Без этого macOS убивает пакет: Code Signature Invalid.
# Подпись по умолчанию ad-hoc. Свой сертификат — только если явно заданы
# AVEDO_SIGN_IDENTITY и (при необходимости) AVEDO_SIGN_KEYCHAIN.
# AVEDO_RELEASE=1 — сборка для выпуска: ad-hoc не допускается, нужен
# долгоживущий сертификат, иначе designated requirement меняется на каждом
# билде и macOS сбрасывает выданные приложению доступы.
# Проверочная сборка может задать отдельный bundle id, чтобы Sparkle не
# писал настройки в домен установленного приложения.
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
if [[ "$modern_built" == "1" ]]; then
  codesign --force "${sign_args[@]}" --identifier "$identifier.mcp-helper" "$modern_dest"
fi
if [[ "$legacy_built" == "1" ]]; then
  codesign --force "${sign_args[@]}" --identifier "$identifier.mcp-helper-legacy" "$legacy_dest"
fi
# Sparkle.framework встраивается вручную — swift build не собирает .app.
# Фреймворк кладётся в Contents/Frameworks, к бинарнику добавляется rpath,
# вложенные XPC-сервисы, Autoupdate и Updater.app подписываются изнутри наружу,
# затем сам фреймворк и только потом приложение.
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
