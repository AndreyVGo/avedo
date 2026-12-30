# Tasks: notes-redesign

- [x] 1. `AvedoCore`: `NotesText` со сниппетом, диапазонами подсветки запроса и короткой датой списка; тесты `NotesTextTests`; единый счётчик поддерева `totalCount` закреплён инвариантом в `NotesWikiTests`.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter Notes` — `NotesTextTests` и `NotesWikiTests` зелёные.

- [x] 2. `NotesView`: трёхпанельная компоновка (дерево, список с хлебными крошками, сниппетами, флагами и счётчиками, читалка с шириной текста 720 pt), тулбар с поиском по всем заметкам, обновлением, меню папок и кнопкой «Новая заметка».
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `NotesView.swift`; `grep -n 'treePane\|listPane\|readerPane\|maxWidth: 720' app/Sources/Avedo/NotesView.swift`.

- [x] 3. Читалка: компактные иконки действий, мета-пилюли, красный баннер защищённой паролем заметки, оранжевый баннер вложений/форматирования с «Текстовая копия» и «Открыть в Заметках», блок вложений, тело абзацами и списками, пустое состояние «Заметка не выбрана».
  Проверка: сборка зелёная; просмотр `NotesView.swift` — `notes-read-only`, `notes-open-in-notes`, `notes-banner-create-text-copy`, `notes-no-selection` на месте.

- [x] 4. Встроенный редактор в читалке: автосохранение через `AvedoAutosave`, статус и отмена одного шага через `AvedoAutosaveFeedback`, «Готово» с Esc и досохранением при переходе к другой заметке или узлу.
  Проверка: сборка зелёная; просмотр `NotesView.swift` — лист `edit` удалён, `notes-edit-title`, `notes-edit-body`, `notes-edit-close`, `notes-auto-undo` используются.

- [x] 5. Поиск с подсветкой по всем заметкам, создание заметки с выбором папки, перемещение и удаление с подтверждением, поповер «К задачам»; сохранены прежние действия, клавиатура (⌘N, Esc, возврат в листах) и accessibility-идентификаторы.
  Проверка: сборка зелёная; `grep -n 'notes-search\|notes-create-\|notes-move-\|notes-delete\|notes-task-\|notes-back' app/Sources/Avedo/NotesView.swift` находит прежние идентификаторы.

- [x] 6. OpenSpec change `notes-redesign`: proposal, design, tasks и дельта `macos-notes`, без архивации.
  Проверка: `openspec validate notes-redesign --strict --no-interactive`; `openspec validate --all`.

- [ ] 7. Ручной смоук в живом приложении с реальными Apple Notes: три панели, поиск с подсветкой, чтение защищённой заметки и заметки с вложениями, правка с автосохранением и отменой, создание/перемещение/удаление, поповер «К задачам» в светлой и тёмной темах.
  Проверка: владелец запускает собранное приложение вручную; агент приложение не запускает и живые заметки не трогает.
