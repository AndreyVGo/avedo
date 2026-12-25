#!/bin/zsh
set -euo pipefail

# Проверка designated requirement (DR) для установщика и для ручной проверки
# перед выпуском. DR — то, чем macOS узнаёт приложение: пока DR не меняется,
# выданные доступы (Календарь, Контакты, Автоматизация, папки) сохраняются
# при обновлении. Ad-hoc подпись даёт DR по cdhash, а cdhash меняется на
# каждом билде, поэтому ad-hoc сборка для выпуска не годится.
#
# Примеры:
#   app/scripts/check-avedo-requirement.sh app/.build/Avedo.app
#   app/scripts/check-avedo-requirement.sh --expect /Applications/Avedo.app app/.build/Avedo.app
#
# Код возврата: 0 — проверки прошли, 1 — подпись не годится, 2 — ошибка вызова.
# Скрипт только читает подпись, keychain не открывает.

usage() {
  cat <<'USAGE'
Проверяет подпись Avedo.app и её designated requirement (DR).

  check-avedo-requirement.sh <Avedo.app>
      Проверить подпись и напечатать DR. Ad-hoc подпись и DR по cdhash — ошибка.

  check-avedo-requirement.sh --expect <эталонный Avedo.app> <новый Avedo.app>
      Дополнительно сравнить DR нового пакета с DR уже установленного:
      установщик обновляет приложение только при совпадении DR.

Код возврата: 0 — успех, 1 — подпись не годится, 2 — ошибка вызова.
USAGE
}

expect=""
app=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --expect)
      if [[ $# -lt 2 ]]; then
        echo "--expect требует путь к эталонному Avedo.app" >&2
        exit 2
      fi
      expect="$2"
      shift 2
      ;;
    -*)
      echo "неизвестный аргумент: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [[ -n "$app" ]]; then
        echo "лишний аргумент: $1" >&2
        usage >&2
        exit 2
      fi
      app="$1"
      shift
      ;;
  esac
done

if [[ -z "$app" ]]; then
  usage >&2
  exit 2
fi
if [[ ! -d "$app" ]]; then
  echo "пакет не найден: $app" >&2
  exit 2
fi

problems=()
fail() {
  problems+=("$1")
}

require_app() {
  # Не называть переменную path: в zsh она связана с PATH.
  local target="$1"
  local label="$2"
  if [[ ! -d "$target" ]]; then
    echo "$label: пакет не найден: $target" >&2
    exit 2
  fi
  local verify_output
  if ! verify_output="$(codesign --verify --strict --deep "$target" 2>&1)"; then
    fail "$label: проверка подписи не прошла: $(printf '%s\n' "$verify_output" | tail -1)"
  fi
  local info
  info="$(codesign -d --verbose=4 "$target" 2>&1 || true)"
  if [[ "$info" == *"Signature=adhoc"* ]]; then
    fail "$label: подпись ad-hoc"
  fi
  local signature_id
  signature_id="$(printf '%s\n' "$info" | sed -n 's/^Identifier=//p' | head -1)"
  local bundle_id
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)"
  if [[ -n "$bundle_id" && -n "$signature_id" && "$bundle_id" != "$signature_id" ]]; then
    fail "$label: CFBundleIdentifier ($bundle_id) не совпадает с Identifier подписи ($signature_id)"
  fi
  local dr
  dr="$(codesign -d -r- "$target" 2>&1 | sed -n 's/^[# ]*designated => //p')"
  if [[ -z "$dr" ]]; then
    fail "$label: designated requirement не читается"
  elif [[ "$dr" == cdhash* ]]; then
    fail "$label: DR опирается на cdhash, подпись нестабильна"
  fi
  printf '%s\n' "--- $label: $target"
  printf '%s\n' "$info" | sed -n -e 's/^Identifier=/Identifier= /p' -e 's/^Authority=/Authority= /p' -e 's/^TeamIdentifier=/TeamIdentifier= /p' -e 's/^CDHash=/CDHash= /p' -e 's/^Signature=/Signature= /p'
  echo "DR: ${dr:-<нет>}"
  DR_RESULT="$dr"
}

DR_RESULT=""
require_app "$app" "новый пакет"
new_dr="$DR_RESULT"

if [[ -n "$expect" ]]; then
  DR_RESULT=""
  require_app "$expect" "эталон"
  old_dr="$DR_RESULT"
  if [[ -z "$new_dr" || -z "$old_dr" ]]; then
    fail "сравнение DR невозможно: DR не читается"
  elif [[ "$new_dr" != "$old_dr" ]]; then
    fail "DR не совпадает с эталоном: обновление сбросит доступы"
    echo "DR эталона: $old_dr" >&2
    echo "DR нового:  $new_dr" >&2
  else
    echo "DR совпадает с эталоном"
  fi
fi

if [[ ${#problems[@]} -gt 0 ]]; then
  echo "проверка подписи не прошла:" >&2
  for problem in "${problems[@]}"; do
    echo "  - $problem" >&2
  done
  exit 1
fi
echo "подпись подходит для обновления"
