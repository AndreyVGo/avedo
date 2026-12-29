# Design: notes-automation-not-running

## Причина

`AEDeterminePermissionToAutomateTarget` для незапущенного приложения возвращает `procNotFound` (`-600`), а не `noErr` и не `errAEEventNotPermitted` (`-1743`). Старый `consent` трактовал `-600` как отказ и не запускал JXA-скрипт.

## Решение

Добавлен `nonisolated static func consentAllows(_ status: OSStatus) -> Bool`: `true` для `noErr` и `procNotFound`, `false` для остальных. При `procNotFound` скрипт запускает Notes и получает нормальный TCC-ответ; если пользователь откажет, очередь вернёт `nil` и сбросит `consentGranted`, как и раньше. Отдельный диалог и новая подсказка не нужны.

## Проверки

- `NotesPermissionTests.notRunningTargetIsNotARefusal`.
- Ручной смоук: закрыть Notes, открыть «Заметки» в Avedo — список загружается без ручного запуска Notes; при отказе в автоматизации по-прежнему показывается ошибка.
