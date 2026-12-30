# Tasks: task-window-redesign

- [x] 1. Расширить модель только для окна задачи: `TaskComment`, `WorkCard.commentEntries`, `TaskLimits.commentMaxLength`, `AvedoModel.addTaskComment` с совместимым счётчиком `comments` и одним шагом отмены.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter TaskWindowTests` — `commentFeedRoundTripsAndKeepsLegacyCount` зелёный.

- [x] 2. Хранилище `FileAvedoStore`: читать и писать `commentEntries` только при непустой ленте, отклонять битое значение, не менять байты старых файлов без ленты.
  Проверка: `TaskWindowTests` — `legacyTaskFileWithoutCommentsKeepsExactBytes` и `malformedCommentEntriesRejectsTheFile` зелёные; существующие `TaskNotesTests`, `TaskTreeTests`, `ArtifactsLinksTests` не сломаны.

- [x] 3. Пересобрать `TaskWindowView` по макету: редактируемое название с `setTitle`, строка статуса, пикер квадранта, «Закрыть/Вернуть», `AvedoAutosaveFeedback`, сворачиваемые секции, описание первым блоком, сетка типизированных полей с `DatePicker`/ссылкой/флажком/выбором/ответственным.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `TaskWindowView.swift`; идентификаторы `task-window-title`, `task-status`, `task-quadrant`, `task-close`, `task-description`, `task-who`, `task-field-<id>`, `task-field-remove-<id>`, `task-field-error-<id>`, `task-add-field` на месте.

- [x] 4. Сгруппировать связи «Заказчик / Договор / Проект / Своя», сохранить поисковые пикеры писем и заметок с автофокусом, ленту комментариев с отправкой, компактные действия строк переписки/заметок и переиспользование `ArtifactsSectionView`.
  Проверка: просмотр `TaskWindowView.swift`; `git diff -- app/Sources/Avedo/TaskWindowView.swift` показывает прежние `accessibilityIdentifier` строк и пикеров; сборка зелёная.

- [x] 5. Убрать видимые поясняющие подсказки «Поля общие для всех задач» и оговорки в поповерах писем/заметок, оставить короткие пустые состояния и `.help`.
  Проверка: `grep -n 'Поля общие для всех задач\|Только проиндексированные' app/Sources/Avedo/TaskWindowView.swift` не находит совпадений.

- [x] 6. OpenSpec change `task-window-redesign`: proposal, design, tasks и дельта `task-window`, без архивации.
  Проверка: `openspec validate task-window-redesign --strict --no-interactive`; `openspec validate --all`.

- [ ] 7. Полная сборка и полный прогон тестов без запуска и установки приложения.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel`.

- [ ] 8. Перенести новые строки локализации в `ru` и `en` отдельным изменением (по условию задачи файлы `Localizable.strings` не трогались).
  Проверка: ключи из отчёта исполнителя добавлены в оба файла, `plutil -lint` зелёный.

- [ ] 9. Ручной смотр окна задачи в собранном приложении в светлой и тёмной темах: название, статус, квадрант, автосохранение, поля всех типов, связи, комментарии, пикеры, секции.
  Проверка: владелец запускает приложение вручную; агент приложение не запускает.
