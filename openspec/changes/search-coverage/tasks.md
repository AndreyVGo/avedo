# Tasks: search-coverage

- [x] 1. `GlobalSearchKind` и `GlobalSearchSession.groupOrder`: виды `project`, `company`, `person`, заголовки «Проекты»/«Компании»/«Контакты», метки «Проект»/«Компания»/«Контакт», лимит 8, порядок Задачи → Проекты → Заметки → Письма → Компании → Контакты → Решения; смысловые строки только для task/note/mail.
  Проверка: `swift test --package-path app --filter GlobalSearchCoverageSessionTests` — `newGroupsFollowFixedOrderAndHaveNoSemanticRows`, `groupLimitAppliesToNewGroups`.

- [x] 2. `GlobalSearchSnapshot`, `GlobalSearchCacheKey`, `GlobalSearchPreparedCache`: проекты, компании, люди и версии их изменений; инвалидация кэша без записи в Store/JSON; сохранение фонового расчёта и generation/отмены.
  Проверка: `swift test --package-path app --filter GlobalSearchCoverageSessionTests` — `preparedCacheInvalidatesWhenContractsCompaniesOrPeopleChange`, `captureKeyTracksVersionChangesOfDirectories`; `GlobalSearchBenchmarkTests.preparedSearchMatchesBaseline`.

- [x] 3. `GlobalSearchLexicon`: рекурсивный поиск проектов по дереву `ContractNode` (название, вид, имена и роли участников по id), компании (название, вид, email, телефон, заметка), контакты (имя, вид, контакты, заметка, компания по `companyID`); пустые названия пропускаются, без дублей, excerpt, стабильный порядок, лимит, `project:`/`company:`/`person:`.
  Проверка: `swift test --package-path app --filter GlobalSearchCoverageLexiconTests` — рекурсия дерева, участники/роли, компании, контакты, ранжирование/лимит, пустые названия.

- [x] 4. Открытие результата: `openGlobalSearchHit` для проекта/компании/контакта переключает раздел и открывает карточку через общие `openContractID`/`openCompanyID`/`openPersonID` в `AvedoModel`; `ContractsView`, `CompaniesView`, `PeopleView` забирают target в `onAppear`/`onChange` и сбрасывают его, не меняя обычную навигацию; `model.query`, `channelText` и доска не меняются.
  Проверка: `swift test --package-path app --filter GlobalSearchCoverageSessionTests` — `openingProjectCompanyAndPersonKeepsQueryChannelAndBoard`, `openingMissingCardChangesNothing`; просмотр вьюх.

- [x] 5. Быстрые действия панели: `GlobalLink` builder/парсер `avedo://open`, `⌘C` и контекстное меню копируют ссылку выбранной строки, `⌘C` не перехватывает выделенный текст в поле; кнопка и пункт «Создать задачу» (disabled для пустого запроса, id `search-panel-create-task`/`search-panel-create-task-menu`), модель создаёт задачу с trimmed-названием до 200 символов в разделе «Задачи», открывает её и не меняет `query`/`channelText`.
  Проверка: `swift test --package-path app --filter GlobalLinkTests`; `swift test --package-path app --filter GlobalSearchCoverageSessionTests` — `createTaskFromQueryCreatesOpensAndKeepsQueryAndChannel`, `createTaskFromQueryCapsTitleLength`, `sessionCreateTaskUsesCurrentQuery`; просмотр `SearchPanelController.swift`.

- [x] 6. Глубокие ссылки `avedo://open?kind=...&id=...`: `AvedoAppDelegate` и `SpotlightDeepLinkRouter` маршрутизируют на тот же `openGlobalSearchHit`/`openSpotlightTarget`, очередь до `attach`, `MainWindowOpener` при закрытом окне, `NSAlert` «Элемент не найден.» для удалённого элемента, заметки/письма через существующие `openNoteFromGlobalSearch`/`openMailFromGlobalSearch`; `avedo://search` не изменён.
  Проверка: `swift test --package-path app --filter SystemLinksTests` — парсинг/чужие ссылки, очередь до готовности, каждый kind, удалённый элемент, закрытое окно; `swift test --package-path app --filter GlobalLinkTests`; `GlobalSearchCoverageSessionTests.spotlightTargetsOpenProjectCompanyAndPersonCards`.

- [x] 7. Локализация ru/en и OpenSpec: строки «Контакт», «Скопировать ссылку», «Создать задачу» в обоих языках; change `search-coverage` с дельтой `search-window`, не архивирован.
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `openspec validate search-coverage --strict --no-interactive`; `openspec validate --all`.

- [x] 8. Полный прогон и бенчмарк.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app` (сборка зелёная); `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --parallel` (871 тест в 79 наборах, все прошли); `./app/scripts/search-benchmark.sh` — `n=10000`: baselineWarmAvg 293.3 мс, variantAWarmAvg 129.9 мс, memoryDelta 8.4 МБ, `preparedSearchMatchesBaseline` прошёл.
