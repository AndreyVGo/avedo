# Tasks: artifacts-redesign

- [x] 1. `AvedoCore`: `ArtifactAvailabilityFilter`, `missingCount`, фильтр доступности в `ArtifactSpace.entries(for:query:type:availability:)` и счётчики `availabilityCounts(for:query:type:)`; тест в `ArtifactsSpaceTests`.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter ArtifactsSpaceTests`; просмотр `ArtifactsSpace.swift` и `ArtifactsSpaceTests.swift`.

- [x] 2. `ArtifactsSpaceView`: тулбар со счётчиком пропавших и переходом к ним, дерево областей, строки 36 px с плиткой типа, названием, метаданными, датой, пометкой пропажи и видимыми кнопками, сегментированный фильтр доступности со счётчиками, подсветка поиска, меню типа, группы дат; сохранены прежние `artifacts-*` идентификаторы и действия Finder.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `ArtifactsSpaceView.swift`; `grep -n 'artifacts-row-\|artifacts-scope-\|artifacts-search\|artifacts-type-filter\|artifacts-missing-' app/Sources/Avedo/ArtifactsSpaceView.swift`.

- [x] 3. `ArtifactsSpaceView`: панель сведений (тип, размер, даты, путь, связи, статус, кнопки с disabled для пропавших) и её скрытие на узком окне; пустое состояние с кнопкой перехода к пропавшим.
  Проверка: просмотр `ArtifactsSpaceView.swift` — `showsInspector = width >= 760`, `disabled(!available)`, `inspectorContent`, `inspectorEmpty`; сборка зелёная.

- [x] 4. `ArtifactsSpaceView`: клавиатурная навигация через `MailKeyMonitor` — `↑`/`↓`, `Enter`, `/`, `⌘F`, `Esc`; прокрутка к выбранной строке через `ScrollViewReader`.
  Проверка: просмотр `handleKey`, `moveSelection`, `MailKeyMonitor` в `ArtifactsSpaceView.swift`; сборка зелёная.

- [x] 5. Переиспользование `ArtifactDisplay` для подписи типа, метаданных и системного цвета категории; новые строки локализации перечислены в отчёте, файлы `Localizable.strings` не изменялись.
  Проверка: `git status --short app/Support/Localization` пуст для изменений этой задачи; просмотр `ArtifactDisplay` в `ArtifactsSectionView.swift`.

- [x] 6. OpenSpec change `artifacts-redesign`: proposal, design, tasks и дельта `macos-artifacts-space`, без архивации.
  Проверка: `openspec validate artifacts-redesign --strict --no-interactive`; `openspec validate --all`.

- [x] 7. Сборка и тесты артефактов без запуска и установки приложения.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter Artifact`.

- [ ] 8. Ручной смоук в живом приложении: три панели, фильтр доступности, подсветка поиска, действия строки и панели сведений, клавиатура, скрытие панели на узком окне в светлой и тёмной темах.
  Проверка: владелец запускает собранное приложение вручную; агент приложение не запускает.
