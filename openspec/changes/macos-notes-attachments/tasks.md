# Tasks

## 1. Метаданные вложений в JXA и модели

- [ ] 1.1 `NotesScript`: `attachmentItemsOf(note)` вместо `attachmentsOf` — массив `{ name, id, contentIdentifier, url, contentType }`, каждое поле читается защитно, отсутствующие поля пустые, ошибка `attachments()` даёт пустой массив; `readNoteOp` отдаёт `attachments` числом и `attachmentItems` списком; у защищённой заметки список пустой; только Apple Events, без `NoteStore.sqlite` и без чтения файлов вложений. Проверка: `node --check` на извлечённом `NotesScript.source`; `swift test --package-path app --filter NotesTests` на разбор ответа с вложениями, без вложений и с ошибкой вложений.
- [ ] 1.2 `DeskNoteAttachment` (`name`, опциональные `contentIdentifier`, `contentType`, `url`, `id`) и `DeskNoteBody.attachmentItems: [DeskNoteAttachment] = []`; терпимый разбор `attachmentItems` и числа вложений в `NotesExchange.body` (старый ответ без списка, ответ с числом вместо списка, элементы без имени); согласование числа и длины списка; `NotesScriptStore.read` передаёт список. Проверка: `swift test --package-path app --filter NotesTests` на старый и новый ответ, отсутствующие поля, битые элементы и согласование числа.
- [ ] 1.3 Локальный индекс: `NotesIndexEntry.attachments` хранит только число; `recordNoteBody` записывает число вложений и не сохраняет список; `notes-index.json` не содержит `attachmentItems`. Проверка: `swift test --package-path app --filter NotesTests`: в JSON индекса только `attachments` числом, список вложений не пишется, старый индекс без поля читается.

## 2. Читалка заметки

- [ ] 2.1 `NotesView`: блок «Вложения» в читалке при числе вложений больше нуля — строки вложений (имя или «Вложение N», подпись `contentIdentifier`/типа, если есть), число и подсказка, когда список ещё не получен (тело из индекса), системная кнопка «Открыть заметку в Заметках» (`showNoteInApp`); у защищённой заметки список не показывается, кнопка остаётся; файл вложения не открывается и не сохраняется, `NSWorkspace`/`NSSavePanel` не используются. Проверка: `swift build --package-path app`; ручной смоук заметки с вложениями и без, защищённой заметки, заметки из индекса.

## 3. Завершение

- [ ] 3.1 Проверить границы: в коде нет обращения к `NoteStore.sqlite` и файлам хранилища «Заметок», нет открытия или сохранения файла вложения, нет размера вложения; `swift test --package-path app`; тесты не читают живые «Заметки» и `data/*`; синхронизировать каноническую спеку `macos-notes` и архивировать изменение после приёмки. Проверка: `openspec validate macos-notes-attachments --strict --no-interactive` и `openspec validate --all` проходят, `swift test --package-path app` проходит, поиск по коду не находит `NoteStore.sqlite` и `NSSavePanel`.
- [ ] 3.2 Пересобрать `Desk.app` через `app/scripts/install-desk.sh` и пройти ручной смоук: заметка с вложениями показывает число и список имён, «Открыть заметку в Заметках» открывает её в «Заметках» и не меняет, защищённая заметка не падает, в `notes-index.json` только число вложений. Проверка: список смоука пройден, в git и `data/` данных заметок нет.
