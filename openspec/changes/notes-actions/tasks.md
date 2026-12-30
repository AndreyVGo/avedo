# Tasks: notes-actions

- [x] 1. `AvedoCore`: `notePlainTextForCopy`, `copyNoteText`, `canCreateTextCopy`, `createTextCopy`, `textCopyTitle` и защита от повторного создания в `AvedoModel+Notes`/`AvedoModel`; уведомления через `notesNoteNotice`; исходная заметка не меняется; копия создаётся через `notesStore.create` в той же папке.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter NotesActionsTests` — plaintext из тела и индекса, отказ protected/empty/unloaded/missing, копия с plaintext без вложений и форматирования в нужной папке, неизменность исходника, ошибка store, повторный клик и заголовок зелёные.

- [x] 2. `NotesView`: контекстное меню и доступные действия строки «Открыть в Заметках», «Скопировать текст», «Создать текстовую копию»; кнопки читалки «Скопировать текст» и «Создать текстовую копию»; буфер обмена получает только plaintext; выбор, раздел и тело не ломаются.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `NotesView.swift`; `grep -n 'notes-copy-text\|notes-create-text-copy\|notes-row-open-in-notes\|notes-row-copy-text\|notes-row-create-text-copy' app/Sources/Avedo/NotesView.swift` находит все действия.

- [x] 3. Локализация ru/en новых строк действий и уведомлений.
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` набора ключей ru/en пуст.

- [x] 4. Сохранить прежние гарантии: безопасная правка и автосохранение заметок, вложения и фоновая индексация.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter 'NotesTests|NoteEditSafetyTests|NotesIndexingTests|AvedoAutosaveTests'`.

- [x] 5. OpenSpec change `notes-actions` с дельтой `macos-notes`, без архивации.
  Проверка: `openspec validate notes-actions --strict --no-interactive`; `openspec validate --all`.

- [x] 6. Полный прогон сборки и тестов.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app` — полный параллельный прогон зелёный.
