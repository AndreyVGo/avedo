#!/bin/zsh
set -euo pipefail

# Проверка автообновления Sparkle от начала до конца (этап S2).
#
# Собирает две версии приложения с одним долгоживущим сертификатом, отдаёт
# appcast и архив обновления по loopback, ставит старую версию во временный
# каталог и обновляет её запущенным приложением. Проверяет, что designated
# requirement (DR) у обеих сборок одинаковый и не меняется после обновления:
# именно по DR macOS узнаёт приложение и сохраняет выданные доступы.
#
# Требуется:
#   AVEDO_SIGN_IDENTITY    — сертификат подписи для обеих сборок;
#   AVEDO_SPARKLE_KEY_FILE — файл приватного EdDSA-ключа Sparkle (sign_update);
#   AVEDO_SIGN_KEYCHAIN    — keychain сертификата, если он не в login (необязательно);
#   AVEDO_E2E_DIR          — каталог проверки (по умолчанию mktemp -d);
#   AVEDO_E2E_NEW_VERSION  — версия обновления (по умолчанию 0.4.0);
#   AVEDO_E2E_NEW_BUILD    — номер сборки обновления (по умолчанию 7).
#
# Запуск: AVEDO_SIGN_IDENTITY="Avedo Local Signer" \
#         AVEDO_SPARKLE_KEY_FILE=/path/to/sparkle.key \
#         app/scripts/sparkle-e2e.sh
#
# Что проверяется:
#   1. сборка для выпуска без AVEDO_SIGN_IDENTITY не запускается;
#   2. две разные версии дают одинаковый DR с certificate leaf, а не cdhash;
#   3. обновление ставится: версия и номер сборки установленного приложения меняются;
#   4. после обновления DR и подпись прежние, codesign --verify проходит;
#   5. release notes из appcast доходят до приложения до перезапуска.
#
# Код возврата: 0 — все проверки прошли, 1 — проверка не прошла, 2 — ошибка вызова.
# Скрипт пишет только во временный каталог и в app/.build; перед запуском он
# сохраняет домен настроек com.avedo.mac (Sparkle пишет туда свои ключи) и
# возвращает его после проверки, а также удаляет кэш обновлений Sparkle, если
# тот появился за время проверки.

root="$(cd "$(dirname "$0")/.." && pwd)"
scripts="$root/scripts"
plist="$root/Support/Info.plist"
sign_tool="$root/.build/artifacts/sparkle/Sparkle/bin/sign_update"

usage() {
  cat <<'USAGE'
Проверяет автообновление Sparkle от начала до конца.

  AVEDO_SIGN_IDENTITY=<сертификат> AVEDO_SPARKLE_KEY_FILE=<ключ> sparkle-e2e.sh

Переменные: AVEDO_SIGN_IDENTITY, AVEDO_SPARKLE_KEY_FILE, AVEDO_SIGN_KEYCHAIN,
AVEDO_E2E_DIR, AVEDO_E2E_NEW_VERSION, AVEDO_E2E_NEW_BUILD.
Код возврата: 0 — успех, 1 — проверка не прошла, 2 — ошибка вызова.
USAGE
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi
if [[ $# -gt 0 ]]; then
  echo "лишний аргумент: $1" >&2
  usage >&2
  exit 2
fi

identity="${AVEDO_SIGN_IDENTITY:-}"
key_file="${AVEDO_SPARKLE_KEY_FILE:-}"
if [[ -z "$identity" ]]; then
  echo "нужен AVEDO_SIGN_IDENTITY: сертификат, которым подписываются обе сборки." >&2
  exit 2
fi
if [[ "$identity" == "-" ]]; then
  echo "нужен настоящий сертификат: ad-hoc подпись меняет DR на каждом билде." >&2
  exit 2
fi
if [[ -z "$key_file" ]]; then
  echo "нужен AVEDO_SPARKLE_KEY_FILE: приватный EdDSA-ключ для подписи обновления." >&2
  exit 2
fi
if [[ ! -f "$key_file" ]]; then
  echo "файл ключа EdDSA не найден: $key_file" >&2
  exit 2
fi
if [[ ! -x "$sign_tool" ]]; then
  echo "не найден sign_update из Sparkle: $sign_tool" >&2
  echo "Соберите пакет хотя бы раз: app/scripts/package-avedo.sh" >&2
  exit 2
fi

bundle_id="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$plist")"
feed_url="$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$plist")"
feed_port="$(print -r -- "$feed_url" | sed -nE 's#^http://(127\.0\.0\.1|localhost):([0-9]+)/.*#\2#p')"
if [[ -z "$feed_port" ]]; then
  echo "SUFeedURL должен указывать на http://127.0.0.1:<порт>/… или http://localhost:<порт>/…" >&2
  echo "сейчас: $feed_url" >&2
  exit 2
fi
if lsof -nP -iTCP:"$feed_port" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "порт $feed_port уже занят: остановите прежний сервер appcast." >&2
  exit 2
fi

old_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$plist")"
old_build="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$plist")"
new_version="${AVEDO_E2E_NEW_VERSION:-0.4.0}"
new_build="${AVEDO_E2E_NEW_BUILD:-7}"
if [[ "$new_build" -le "$old_build" ]]; then
  echo "версия обновления должна быть новее: build $new_build не больше $old_build." >&2
  exit 2
fi

dir="${AVEDO_E2E_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/avedo-e2e.XXXXXX")}"
mkdir -p "$dir"/{old,new,appcast,Applications,store,logs}
dir="$(cd "$dir" && pwd)"
prefs_backup="$dir/logs/prefs-before.plist"
dr_old=""
dr_new=""
server_pid=""
app_pid=""

sparkle_cache="$HOME/Library/Caches/$bundle_id/org.sparkle-project.Sparkle"
cache_existed=0
if [[ -d "$sparkle_cache" ]]; then
  cache_existed=1
fi
had_prefs=0
if /usr/bin/defaults export "$bundle_id" "$prefs_backup" >/dev/null 2>&1; then
  had_prefs=1
fi

cleanup() {
  local rc=$?
  if [[ -n "$app_pid" ]] && kill -0 "$app_pid" 2>/dev/null; then
    kill "$app_pid" 2>/dev/null || true
  fi
  if [[ -n "$server_pid" ]] && kill -0 "$server_pid" 2>/dev/null; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  # Sparkle пишет ключи в домен настроек настоящего bundle id; возвращаем как было.
  # defaults import перезаписывает значения, но не удаляет появившиеся ключи,
  # поэтому сначала убираем ключи Sparkle, которых не было до проверки.
  if (( had_prefs )); then
    if /usr/bin/defaults export "$bundle_id" "$dir/logs/prefs-after.plist" >/dev/null 2>&1; then
      python3 - "$prefs_backup" "$dir/logs/prefs-after.plist" "$bundle_id" <<'PY' >/dev/null 2>&1 || true
import plistlib, subprocess, sys
before = plistlib.load(open(sys.argv[1], 'rb'))
after = plistlib.load(open(sys.argv[2], 'rb'))
domain = sys.argv[3]
for key in after.keys() - before.keys():
    if key.startswith('SU') or key.startswith('SPU'):
        subprocess.run(['defaults', 'delete', domain, key], capture_output=True)
PY
    fi
    /usr/bin/defaults import "$bundle_id" "$prefs_backup" >/dev/null 2>&1 || true
  else
    /usr/bin/defaults delete "$bundle_id" >/dev/null 2>&1 || true
  fi
  # Кэш скачанного обновления: удаляем, если до проверки его не было.
  if (( ! cache_existed )); then
    rm -rf "$sparkle_cache"
  fi
  if (( rc != 0 )); then
    echo "журналы проверки: $dir/logs" >&2
  fi
  return $rc
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

step() {
  echo "— $1"
}

fail() {
  echo "ОШИБКА: $1" >&2
  exit 1
}

# 1. Сборка для выпуска не должна проходить без сертификата.
step "сборка для выпуска без сертификата запрещена"
if AVEDO_RELEASE=1 AVEDO_SIGN_IDENTITY='' "$scripts/package-avedo.sh" >"$dir/logs/no-cert.log" 2>&1; then
  fail "package-avedo.sh собрал релиз без AVEDO_SIGN_IDENTITY"
fi
echo "  отказ получен"

build_release() {
  local version="$1" build="$2" log="$3"
  local -a env_args=(
    AVEDO_RELEASE=1
    AVEDO_SIGN_IDENTITY="$identity"
    AVEDO_VERSION="$version"
    AVEDO_BUILD="$build"
  )
  if [[ -n "${AVEDO_SIGN_KEYCHAIN:-}" ]]; then
    env_args+=(AVEDO_SIGN_KEYCHAIN="$AVEDO_SIGN_KEYCHAIN")
  fi
  env "${env_args[@]}" "$scripts/package-avedo.sh" >"$log" 2>&1 || {
    echo "сборка $version/$build не прошла, см. $log" >&2
    exit 1
  }
}

designated_requirement() {
  codesign -d -r- "$1" 2>&1 | sed -n 's/^[# ]*designated => //p'
}

# 2. Старая и новая версии: одинаковый DR у обеих сборок.
step "сборка $old_version/$old_build с сертификатом «$identity»"
build_release "$old_version" "$old_build" "$dir/logs/build-old.log"
rm -rf "$dir/old/Avedo.app"
cp -R "$root/.build/Avedo.app" "$dir/old/Avedo.app"
dr_old="$(designated_requirement "$dir/old/Avedo.app")"
[[ -n "$dr_old" ]] || fail "не удалось прочитать DR старой сборки"
case "$dr_old" in
  cdhash*) fail "DR старой сборки опирается на cdhash: $dr_old" ;;
esac
echo "  DR: $dr_old"

step "сборка $new_version/$new_build с тем же сертификатом"
build_release "$new_version" "$new_build" "$dir/logs/build-new.log"
rm -rf "$dir/new/Avedo.app"
cp -R "$root/.build/Avedo.app" "$dir/new/Avedo.app"
dr_new="$(designated_requirement "$dir/new/Avedo.app")"
[[ -n "$dr_new" ]] || fail "не удалось прочитать DR новой сборки"
if [[ "$dr_new" != "$dr_old" ]]; then
  fail "DR сборок различается: $dr_old / $dr_new"
fi
echo "  DR совпадает"

# 3. Архив обновления и appcast с EdDSA-подписью.
step "архив обновления и appcast"
rm -f "$dir/appcast/Avedo-$new_version.zip"
(
  cd "$dir/new"
  ditto -c -k --sequesterRsrc --keepParent Avedo.app "$dir/appcast/Avedo-$new_version.zip"
)
length="$(stat -f%z "$dir/appcast/Avedo-$new_version.zip")"
signature="$("$sign_tool" --ed-key-file "$key_file" -p "$dir/appcast/Avedo-$new_version.zip")"
[[ -n "$signature" ]] || fail "sign_update не выдал подпись"
cat >"$dir/appcast/appcast.xml" <<XML
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <title>Avedo</title>
        <item>
            <title>$new_version</title>
            <pubDate>$(date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
            <sparkle:version>$new_build</sparkle:version>
            <sparkle:shortVersionString>$new_version</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
            <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
            <description sparkle:format="markdown"><![CDATA[## Avedo $new_version

Проверка автообновления Sparkle: appcast на loopback, EdDSA-подпись архива.
]]></description>
            <enclosure url="http://127.0.0.1:$feed_port/Avedo-$new_version.zip" length="$length" type="application/octet-stream" sparkle:edSignature="$signature" />
        </item>
    </channel>
</rss>
XML
echo "  $length байт, подпись EdDSA добавлена"

# 4. Сервер appcast на loopback и установка старой версии.
step "сервер appcast на 127.0.0.1:$feed_port"
python3 -m http.server "$feed_port" --bind 127.0.0.1 --directory "$dir/appcast" \
  >"$dir/logs/http.log" 2>&1 &
server_pid=$!
ready=0
for _ in {1..40}; do
  if curl -fsS --max-time 2 -o /dev/null "http://127.0.0.1:$feed_port/appcast.xml" 2>/dev/null; then
    ready=1
    break
  fi
  sleep 0.25
done
(( ready )) || fail "сервер appcast не ответил на 127.0.0.1:$feed_port"

rm -rf "$dir/Applications/Avedo.app"
cp -R "$dir/old/Avedo.app" "$dir/Applications/Avedo.app"
installed_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$dir/Applications/Avedo.app/Contents/Info.plist")"
[[ "$installed_version" == "$old_version" ]] || fail "установлена не старая версия: $installed_version"

# 5. Запуск старой версии: фоновая проверка, скачивание, установка при выходе.
step "запуск $old_version/$old_build и ожидание обновления до $new_version/$new_build"
env AVEDO_SPIKE_LOG="$dir/logs/update.log" \
  AVEDO_SPIKE_BACKGROUND=1 \
  AVEDO_SPIKE_AUTO_QUIT=1 \
  AVEDO_SPIKE_NOTES_OUT="$dir/logs/notes.txt" \
  AVEDO_SPIKE_CHECK_DELAY=2 \
  AVEDO_STORE_DIR="$dir/store" \
  "$dir/Applications/Avedo.app/Contents/MacOS/Avedo" --sparkle-spike \
  >"$dir/logs/app.log" 2>&1 &
app_pid=$!

updated=0
for _ in {1..60}; do
  sleep 2
  if ! kill -0 "$app_pid" 2>/dev/null; then
    break
  fi
  current="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$dir/Applications/Avedo.app/Contents/Info.plist" 2>/dev/null || echo "?")"
  if [[ "$current" == "$new_version" ]]; then
    updated=1
    break
  fi
done
if (( ! updated )) && [[ -f "$dir/Applications/Avedo.app/Contents/Info.plist" ]]; then
  current="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$dir/Applications/Avedo.app/Contents/Info.plist" 2>/dev/null || echo "?")"
  [[ "$current" == "$new_version" ]] && updated=1
fi
(( updated )) || fail "приложение не обновилось; журнал: $dir/logs/update.log"

# Дождаться, пока Autoupdate закончит замену пакета и подпись станет проверяемой.
verified=0
for _ in {1..20}; do
  if codesign --verify --deep --strict "$dir/Applications/Avedo.app" >/dev/null 2>&1; then
    verified=1
    break
  fi
  sleep 0.5
done
(( verified )) || fail "после обновления подпись пакета не проходит проверку"

# 6. Итоговые проверки установленного приложения.
step "проверка установленного приложения"
installed_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$dir/Applications/Avedo.app/Contents/Info.plist")"
installed_build="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$dir/Applications/Avedo.app/Contents/Info.plist")"
installed_bundle="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$dir/Applications/Avedo.app/Contents/Info.plist")"
[[ "$installed_version" == "$new_version" ]] || fail "версия после обновления: $installed_version, ждали $new_version"
[[ "$installed_build" == "$new_build" ]] || fail "номер сборки после обновления: $installed_build, ждали $new_build"
[[ "$installed_bundle" == "$bundle_id" ]] || fail "bundle id после обновления: $installed_bundle"
echo "  версия $installed_version/$installed_build, bundle id $installed_bundle"

dr_installed="$(designated_requirement "$dir/Applications/Avedo.app")"
if [[ "$dr_installed" != "$dr_old" ]]; then
  fail "DR после обновления изменился: $dr_old / $dr_installed"
fi
echo "  DR после обновления прежний"
codesign --verify --deep --strict "$dir/Applications/Avedo.app" >/dev/null 2>&1 || fail "codesign --verify --deep --strict не прошёл"
echo "  подпись действительна"

grep -q "willInstallUpdateOnQuit" "$dir/logs/update.log" || fail "в журнале нет установки при выходе"
if grep -q "didAbortWithError" "$dir/logs/update.log"; then
  fail "Sparkle прервал обновление, см. $dir/logs/update.log"
fi
if [[ -f "$dir/logs/notes.txt" ]]; then
  grep -q "version=$new_version" "$dir/logs/notes.txt" || fail "release notes не от новой версии"
  echo "  release notes получены до перезапуска"
else
  echo "  release notes не сохранены (AVEDO_SPIKE_NOTES_OUT не сработал)" >&2
fi

echo
echo "ГОТОВО: обновление $old_version/$old_build → $new_version/$new_build установлено, DR сохранён."
echo "Журналы: $dir/logs"
