#!/bin/zsh
set -euo pipefail
setopt null_glob

# Выпуск Avedo с автообновлением: подписанный пакет, ZIP, DMG, SHA256SUMS и
# appcast.xml с EdDSA-подписью архива.
#
# Сборка идёт с AVEDO_RELEASE=1: ad-hoc подпись запрещена, нужен долгоживущий
# сертификат, иначе designated requirement меняется на каждом билде и macOS
# сбрасывает выданные доступы.
#
# Переменные:
#   AVEDO_SIGN_IDENTITY     — сертификат подписи (по умолчанию «Avedo Local Signer»);
#   AVEDO_SIGN_KEYCHAIN     — keychain сертификата, если он не в login;
#   AVEDO_SPARKLE_KEY_FILE  — приватный ключ EdDSA (по умолчанию
#                             ~/Library/Application Support/Avedo/signing/sparkle-eddsa.key);
#   AVEDO_RELEASE_DIR       — каталог выпуска (по умолчанию ../avedo-release);
#   AVEDO_RELEASE_NOTES     — файл заметок о выпуске с разделами
#                             «### English» и «### Русский»
#                             (по умолчанию Support/ReleaseNotes/<версия>.md);
#   AVEDO_ARCH              — архитектура в именах файлов (по умолчанию arm64).
#
# Архив и appcast выкладываются в GitHub Release с тегом v<версия>;
# SUFeedURL приложения указывает на последний релиз.

root="$(cd "$(dirname "$0")/.." && pwd)"
identity="${AVEDO_SIGN_IDENTITY:-Avedo Local Signer}"
key_file="${AVEDO_SPARKLE_KEY_FILE:-$HOME/Library/Application Support/Avedo/signing/sparkle-eddsa.key}"
arch="${AVEDO_ARCH:-arm64}"
top="$(cd "$root/../.." && pwd)"
release_dir="${AVEDO_RELEASE_DIR:-$top/avedo-release}"

fail() {
  echo "$1" >&2
  exit 1
}

[[ -r "$key_file" ]] || fail "нет файла ключа EdDSA: $key_file"
key_permissions="$(stat -f '%Lp' "$key_file")"
if (( (8#$key_permissions & 8#077) != 0 )); then
  fail "ключ EdDSA доступен не только владельцу: $key_file ($key_permissions). Исправьте: chmod 600"
fi

AVEDO_RELEASE=1 AVEDO_SIGN_IDENTITY="$identity" "$root/scripts/package-avedo.sh"

app="$root/.build/Avedo.app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
build="$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")"
notes="${AVEDO_RELEASE_NOTES:-$root/Support/ReleaseNotes/$version.md}"
[[ -r "$notes" ]] || fail "нет заметок о выпуске: $notes"
notes_text="$(cat "$notes")"
if [[ "$notes_text" == *"]]>"* ]]; then
  fail "заметки о выпуске содержат ]]> и не помещаются в CDATA"
fi

sign_tool="$root/.build/artifacts/sparkle/Sparkle/bin/sign_update"
[[ -x "$sign_tool" ]] || fail "нет sign_update из Sparkle: $sign_tool"

mkdir -p "$release_dir"
zip="$release_dir/Avedo-$version-macOS-$arch.zip"
dmg="$release_dir/Avedo-$version-macOS-$arch.dmg"

rm -f "$zip" "$dmg"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
AVEDO_SKIP_PACKAGE=1 AVEDO_VERSION="$version" AVEDO_ARCH="$arch" \
  "$root/scripts/package-dmg.sh" "$dmg" >/dev/null
[[ -s "$zip" ]] || fail "пустой ZIP: $zip"
[[ -s "$dmg" ]] || fail "пустой DMG: $dmg"

( cd "$release_dir" && shasum -a 256 "$(basename "$zip")" "$(basename "$dmg")" > SHA256SUMS )

attributes="$("$sign_tool" -f "$key_file" "$zip")"
signature="$(sed -n 's/.*edSignature="\([^"]*\)".*/\1/p' <<<"$attributes")"
length="$(sed -n 's/.*length="\([^"]*\)".*/\1/p' <<<"$attributes")"
[[ -n "$signature" && -n "$length" ]] || fail "sign_update не вернул подпись архива"
"$sign_tool" -f "$key_file" --verify "$zip" "$signature" >/dev/null 2>&1 || fail "подпись ZIP не проверяется"

download_url="https://github.com/AndreyVGo/avedo/releases/download/v$version/Avedo-$version-macOS-$arch.zip"
pub_date="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
appcast="$release_dir/appcast.xml"
cat > "$appcast" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Avedo</title>
    <link>https://github.com/AndreyVGo/avedo</link>
    <description>Обновления Avedo</description>
    <language>ru</language>
    <item>
      <title>Avedo $version</title>
      <pubDate>$pub_date</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <description sparkle:format="markdown"><![CDATA[$notes_text]]></description>
      <enclosure url="$download_url" length="$length" type="application/octet-stream" sparkle:edSignature="$signature" />
    </item>
  </channel>
</rss>
EOF

if command -v xmllint >/dev/null 2>&1; then
  xmllint --noout "$appcast" || fail "appcast.xml не разбирается"
fi

echo "$zip"
echo "$dmg"
echo "$appcast"
echo "$release_dir/SHA256SUMS"
cat "$release_dir/SHA256SUMS"
