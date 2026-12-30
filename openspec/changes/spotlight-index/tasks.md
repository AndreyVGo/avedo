# Tasks: spotlight-index

- [x] 1. `AvedoCore`: `SpotlightItemKind`/`SpotlightItem`/`SpotlightIndexPlan` (только задачи, заметки, письма; `avedo.<kind>.<id>`; домен `com.avedo.mac.items`; фрагмент ≤120 одной строкой; защищённая заметка без тела; пустые и письма без темы пропускаются) и `SpotlightDeepLink.parse`; тесты плана и разбора ссылок.
  Проверка: `swift test --package-path app --filter 'SpotlightPlanTests|SpotlightDeepLinkTests'`.

- [x] 2. `AvedoCore`: `SpotlightIndexer` с наблюдением за задачами/заметками/письмами/тумблером, debounce 1,5 с, полной пересборкой при старте/включении, инкрементальными правками и удалением исчезнувших, очисткой домена при выключении, состояниями `off/indexing/ready/unavailable/failed`, сборкой плана вне главного потока; тесты с фейковым индексатором.
  Проверка: `swift test --package-path app --filter SpotlightIndexerTests` — выключенный не трогает индекс, включение/инкремент/удаление/выключение/недоступность/ошибка.

- [x] 3. `Avedo`: тонкий `CoreSpotlightIndex` на `CSSearchableIndex.default()` с `UTType`, `title`/`contentDescription`/`identifier`/`kind`, пакетами по 100 и удалением по идентификаторам/домену; `CSSearchableIndex.isIndexingAvailable()`; без сети.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `CoreSpotlightIndex.swift`.

- [x] 4. Настройка: `AvedoSettings.spotlightEnabled` (по умолчанию false), `settings.json` пишет ключ только при включении, `AvedoModel.spotlightEnabled` сохраняется; блок «Spotlight» в «Настройки → Интеграции» с `spotlight-enabled`, короткой подписью и статусом `spotlight-status`; включение пересобирает, выключение очищает домен.
  Проверка: `swift test --package-path app --filter 'PersistPlaceTests|PlacePersistTests'`; `swift build --package-path app`; просмотр `TodaySetup.swift`.

- [x] 5. Открытие из Spotlight: `application(_:continue:restorationHandler:)` в `AvedoAppDelegate`, разбор ссылки, активация приложения и показ основного окна, очередь `SpotlightDeepLinkQueue` до готовности модели, открытие задачи/заметки/письма с загрузкой `mail-index.json`, сообщение для удалённого элемента, `model.query`/канал не меняются.
  Проверка: `swift test --package-path app --filter 'SpotlightDeepLinkQueueTests|SpotlightOpenTests'`; просмотр `AvedoApp.swift`, `CoreSpotlightIndex.swift`.

- [x] 6. Локализация ru/en: «Задачи, заметки и письма.», «Показывать элементы Avedo», «Spotlight», «Индексирую…», «Индекс обновлён.», «Spotlight недоступен.», «Не удалось обновить индекс Spotlight.», «Элемент не найден.».
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` ключей ru/en пуст.

- [x] 7. Полный прогон и OpenSpec без архивации.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`; `openspec validate spotlight-index --strict --no-interactive`; `openspec validate --all`.

- [x] 8. Закрытое основное окно: `MainWindowOpener` с публичным `openWindow(id: "main")`, маршрутизатор открывает окно до элемента или `NSAlert`, очередь до привязки модели, повторные ссылки, удалённая заметка тоже даёт `false` и не меняет место; тесты маршрутизатора и открытия.
  Проверка: `swift test --package-path app --filter 'SpotlightDeepLinkRouterTests|SpotlightOpenTests'`; просмотр `MainWindowOpener.swift`, `CoreSpotlightIndex.swift`, `AvedoModel+Spotlight.swift`.

- [ ] 9. Ручной смоук Spotlight: включить тумблер, дождаться «Индекс обновлён.», найти задачу/заметку/письмо в Spotlight, открыть — приложение активируется, основной экран показывает элемент; закрыть основное окно и повторить — окно открывается один раз, элемент или сообщение «Элемент не найден.» показываются после него; удалить элемент и убедиться, что Spotlight его больше не находит; выключить тумблер и проверить, что элементы Avedo исчезли из Spotlight.
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и проверяет системный Spotlight.
