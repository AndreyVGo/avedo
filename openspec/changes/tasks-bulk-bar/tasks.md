# Tasks

## 1. Шапка окна

- [x] 1.1 Панель `SelectionBar` убрана из шапки окна, в `RootView` не осталось её вызова. Проверка: `grep -rn "SelectionBar" app/Sources` не находит совпадений; `env -u DEVELOPER_DIR swift build --package-path app`.
- [x] 1.2 В разделе «Задачи» при двух и более выбранных карточках верхние меню «Колонка» и «Квадрант» скрыты, в дереве скрыто и верхнее меню «Родитель»; при одной карточке и вне раздела «Задачи» они остаются. Проверка: чтение `RootView.showsInlineBulkBar` (условие `place.section == .tasks`), `env -u DEVELOPER_DIR swift build --package-path app`.

## 2. Строка набора

- [x] 2.1 Строка набора встроена в `TasksView` между строкой синхронизации «Напоминаний» и списком вида задач и показывается только при двух и более выбранных карточках. Проверка: `TasksView.showsBulkSelectionBar`, идентификатор `bulk-selection-bar`, `env -u DEVELOPER_DIR swift build --package-path app`.
- [x] 2.2 В строке есть «Выбрано: N», меню «Статус» и «Квадрант», а в дереве ещё меню «Родитель» с «Корень» и иконки «Развернуть», «Свернуть», «Удалить». Проверка: идентификаторы `bulk-count`, `bulk-status`, `bulk-column-<column>`, `bulk-quadrant`, `bulk-quadrant-<id>`, `bulk-parent`, `bulk-parent-root`, `bulk-expand`, `bulk-collapse`, `bulk-delete`; `env -u DEVELOPER_DIR swift build --package-path app`.
- [x] 2.3 Удаление спрашивает подтверждение с числом задач и вызывает существующие методы набора, отказ ничего не удаляет. Проверка: чтение `requestSelectionDelete()`/`confirmSelectionDelete()`/`cancelSelectionDelete()` в `DeskModel+Selection.swift`, `swift test --package-path app --filter BulkSelectionTests`.
- [x] 2.4 Отчёт набора `bulkNote` показывается под строкой, пустой отчёт не занимает места. Проверка: идентификатор `bulk-note`, `swift test --package-path app --filter BulkSelectionTests`.
- [x] 2.5 Вид строки — системные элементы: `Menu`, `Button` с `controlSize(.small)` и `buttonStyle(.borderless)`, подложка системного фона элементов управления с тонкой системной линией по контуру, без своей палитры, теней и плавающего оверлея. Проверка: чтение `BulkSelectionBar` в `TasksView.swift`, `env -u DEVELOPER_DIR swift build --package-path app`.

## 3. Локализация

- [x] 3.1 Новые строки добавлены в `ru.lproj` и `en.lproj`: «Выбрано: %lld», «Развернуть выбранные задачи», «Свернуть выбранные задачи», «Удалить выбранные задачи». Проверка: `plutil -lint` обоих файлов, совпадение числа и набора ключей.

## 4. Проверки

- [x] 4.1 Полный набор тестов зелёный: 932 теста в 89 наборах. Проверка: `swift package clean --package-path app` и `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`.
- [x] 4.2 Сборка приложения проходит на инструментах Command Line Tools. Проверка: `env -u DEVELOPER_DIR swift build --package-path app`.
- [x] 4.3 OpenSpec проходит проверку. Проверка: `openspec validate tasks-bulk-bar --strict --no-interactive` и `openspec validate --all`.
- [ ] 4.4 Ручная проверка в запущенном Avedo: выделить две карточки на доске и в дереве, перенести, сменить квадрант, сменить родителя, развернуть и свернуть, удалить с подтверждением. Проверка: выполняется владельцем в запущенном приложении; по условиям задачи приложение не запускается и не устанавливается.
