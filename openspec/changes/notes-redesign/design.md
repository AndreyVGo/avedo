# Design: notes-redesign

## Модель и данные

- Новый `AvedoCore/NotesText.swift` содержит чистые функции: `snippet(from:limit:)` схлопывает пробелы и обрезает тело до 92 знаков с многоточием; `highlightRanges(in:query:)` находит совпадения без учёта регистра, пробелы запроса совпадают с любым пробельным промежутком; `listDate(_:now:calendar:locale:)` даёт время для сегодняшней заметки, «Вчера» и «день месяц» для остальных. Файлов и сети функции не трогают.
- Счётчики поддерева уже считает `NotesWiki.buildSnapshot`: `totalCount` рекурсивно объединяет собственные заметки и заметки дочерних узлов и папок, а `AvedoModel.notes(in:)` возвращает тот же список. В `NotesView` число в дереве берётся из `totalCount` для всех узлов (раньше сущность показывала только `noteCount`), число в заголовке списка — из `notesCount(for:)`. Инвариант закреплён тестом в `NotesWikiTests` для каждого узла дерева.
- `AvedoModel+Notes` не меняется: чтение, поиск, создание, перемещение, удаление, текстовая копия и правка идут прежними действиями модели; уведомления остаются в `notesNoteNotice`.

## Интерфейс

- `NotesView.connected` — вертикальная компоновка: плашка уведомления модели, тулбар раздела (поле поиска `notes-search`, очистка `notes-search-clear`, обновление `notes-refresh`, меню папок `notes-menu` / `notes-new-folder` через `EllipsisMenu`, акцентная «Новая заметка» `notes-create` с ⌘N), разделитель и три колонки: дерево 248 pt, список 320 pt, читалка на остаток ширины.
- Дерево (`notes-tree`): заголовок «Папки и сущности», строки `notes-tree-node-<id>` и `notes-tree-toggle-<id>` с иконкой, заголовком и единым счётчиком поддерева; выбранный узел выделяется акцентной подложкой. Поиск больше не сужает дерево: он ищет по всем заметкам, а выбор узла сбрасывает запрос.
- Список: шапка с хлебными крошками `notes-breadcrumbs` / `notes-crumb-<id>` и заголовком `notes-entity-title` либо шапка поиска `notes-search-title` / `notes-search-count` («Поиск: «…»», «Найдено: N»). Строка `note-row-<id>` показывает заголовок, дату, флаги замка и скрепки, двухстрочный сниппет из `notesIndexEntries`, а в поиске — путь и подсветку; контекстное меню и идентификаторы `notes-row-*` сохранены. Пустые состояния — `notes-empty` с кнопкой «Новая заметка» (`notes-empty-create`).
- Читалка (`notes-reader`): шапка с кнопкой «К списку» (`notes-back`), путём заметки и компактными иконками действий `notes-edit`, `notes-copy-text`, `notes-create-text-copy` (при доступной текстовой копии), `notes-move`, `notes-delete`, `notes-to-tasks` с поповером `NotesTaskPicker` и `notes-open-in-app`. Текст ограничен шириной 720 pt по центру.
- Явное чтение только для просмотра: мета-строка `notes-note-meta` с пилюлями «Защищена паролем» (красная) и «Только просмотр» (оранжевая для вложений или форматирования); баннер `notes-read-only` — красный для `NoteEditSafety.locked` с кнопкой «Открыть в Заметках» (`notes-open-in-notes`), оранжевый для `.protected` с кнопками «Текстовая копия» (`notes-banner-create-text-copy`) и «Открыть в Заметках». Тело защищённой заметки заменено карточкой с замком, тело обычной — абзацами и списками с подсветкой (`notes-body`).
- Встроенный редактор: при `NoteEditSafety.editable` (или после уточнения `.unknown` через `prepareNoteForEditing`) читалка показывает поля `notes-edit-title` и `notes-edit-body`, `AvedoAutosaveFeedback` со статусом `notes-auto-status` / ошибкой `notes-auto-error` и отменой одного шага `notes-auto-undo`, кнопку «Готово» (`notes-edit-close`, Esc). Автосохранение идёт с задержкой 800 мс через `AvedoAutosave`, одна запись за раз, отмена не затирает чужие изменения; переход к другой заметке или узлу досохраняет черновик и закрывает редактор.
- Создание: лист `create` с выбором цели (`notes-create-target` / `notes-create-folder`) из сущностей, папок «Заметок» и папки по умолчанию; поля `notes-create-title`, `notes-create-body`, кнопки `notes-create-cancel`, `notes-create-submit`; для сущности — `createNote(in:title:body:)`, для папки — `createNote(title:body:folderID:)`. Перемещение — лист `notes-move-sheet` с секциями «Сущности» и «Папки «Заметок»», идентификаторами `notes-move-entity-<id>`, `notes-move-folder-<id>`, `notes-move-cancel`; после успеха выбирается узел-цель. Удаление — прежний `confirmationDialog` «Удалить заметку?» с сообщением с названием заметки.
- Переиспользованы существующие компоненты: `AvedoPlaceholder`, `AvedoSpacing`, `EllipsisMenu`, `AvedoAutosave`, `AvedoAutosaveFeedback`, `AvedoDateText`, `Plural`, `NotesTaskPicker`.

## Локализация

- `Localizable.strings` в этом изменении не меняется по условию задачи. Новые строки написаны через `Text`/`deskLocalized` и перечислены в отчёте парами ключ — ru — en для последующего добавления в оба файла.

## Проверки

- `env -u DEVELOPER_DIR swift build --package-path app`.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter Notes` (включая `NotesTextTests` и обновлённый `NotesWikiTests`).
- `openspec validate notes-redesign --strict --no-interactive` и `openspec validate --all`.
- Живой смоук с Apple Notes — вручную владельцем; агент приложение не запускает и живые заметки не трогает.
