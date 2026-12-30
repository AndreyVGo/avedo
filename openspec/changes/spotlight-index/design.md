# Design: spotlight-index

## План индексации

`app/Sources/AvedoCore/Spotlight.swift`:

- `SpotlightItemKind` — `task`, `note`, `mail`; локализованный тип для `attributeSet.kind`.
- `SpotlightItem` — `kind`, `sourceID`, `title`, `summary`; `id = "avedo.<kind>.<id>"`. Только короткие атрибуты.
- `SpotlightIndexPlan.build(cards:notes:mail:)` — чистый builder:
  - задачи: непустой заголовок, фрагмент из описания или ответственного;
  - заметки: непустой заголовок, фрагмент из тела индекса, у парольной — только папка;
  - письма: непустая тема, фрагмент `отправитель · начало письма`;
  - пустые заголовки и письма без темы пропускаются; решения и справочники не входят.
  - `snippet` схлопывает пробелы и переносы, режет до 120 символов вместе с «…».
  - элементы сортируются по `id` для стабильного теста; домен `com.avedo.mac.items`.

Полные тела, вложения, ключи, токены и пути не попадают: в атрибуты идут только `title` и `contentDescription`.

## Индексатор

`app/Sources/AvedoCore/SpotlightIndexer.swift` (`@MainActor`):

- `attach(model:autoSync:observe:)` подписывается на `$cards`, `$notesIndexEntries`, `$mailIndexEntries`, `$spotlightEnabled` (без первого события), с debounce 1,5 с; `autoSync` сразу взводит полную пересборку.
- `apply(full:)`: выключенный тумблер — `off` и ничего не трогает, если индекс ещё не наполнялся; включение/старт — `deleteDomain` и полная индексация; дальше — только изменённые элементы (`index`) и исчезнувшие (`delete(identifiers:)`). При выключении — `deleteDomain`, элементы забываются.
- `CSSearchableIndex.isIndexingAvailable()` → `.unavailable` без вызовов системы. Ошибки → `.failed` и `NSLog`, приложение продолжает работать.
- План собирается в `Task.detached`, на главный актор возвращается `SpotlightIndexPlan`; модель читается снимками. Перед сборкой подгружаются локальные индексы заметок и писем; их появление вызывает ещё одну короткую синхронизацию.
- Статус хранится в `AvedoModel.spotlightIndexStatus` (`off`, `indexing`, `ready`, `unavailable`, `failed`) и обновляется через `setSpotlightIndexStatus`; статус не входит в наблюдаемые публикаторы, поэтому петли нет.
- Повторный `apply` во время работы ставит `needsAnotherPass` и повторяется после завершения.

## Адаптер

`app/Sources/Avedo/CoreSpotlightIndex.swift`:

- `CoreSpotlightIndex: SpotlightIndexing` на `CSSearchableIndex.default()`.
- `CSSearchableItem(uniqueIdentifier:domainIdentifier:attributeSet:)` с `title`, `contentDescription`, `identifier`, `kind`, `contentType` (`text` для задач/заметок, `emailMessage` для писем).
- Пакеты по 100 для индексации и удаления; `deleteDomain` — по домену.
- Ошибки возвращаются как `Error?` через `withCheckedContinuation`; сети нет.

## Тумблер и сохранение

- `AvedoSettings.spotlightEnabled` (по умолчанию false), поле `spotlightEnabled` в `settings.json` пишется только как `true`; старый файл читается как выключенный.
- `AvedoModel.spotlightEnabled` сохраняет настройку через `persistPlace`; `$spotlightEnabled` взводит пересборку/очистку.
- Блок «Spotlight» в «Настройки → Интеграции» (после «Заметок»): `Toggle("Показывать элементы Avedo", isOn: $model.spotlightEnabled)`, `accessibilityIdentifier("spotlight-enabled")`, короткая подпись «Задачи, заметки и письма.» и состояние (`spotlight-status`) со спиннером при индексации.

## Открытие из Spotlight

- `AvedoAppDelegate` реализует `application(_:continue:restorationHandler:)`: принимает `CSSearchableItemActionType`, берёт `CSSearchableItemActivityIdentifier` и передаёт маршрутизатору. `NSUserActivityTypes` не нужен: обрабатывается системный тип.
- `SpotlightDeepLinkRouter` разбирает `SpotlightDeepLink.parse` (префиксы `avedo.task.`, `avedo.note.`, `avedo.mail.`, остаток — целиком), просит `MainWindowOpener` показать и активировать основное окно через публичный `openWindow(id: "main")` и только после этого вызывает `openSpotlightTarget` или `NSAlert`. Запросы редактирования и поиска не трогаются.
- `AvedoModel.openSpotlightTarget` (`AvedoModel+Spotlight.swift`): задача — проверка `card(id)` и `open(id)`; заметка — `loadNotesIndexIfNeeded()`, проверка записи и `openNoteFromGlobalSearch`; письмо — `await ensureMailIndexLoaded()`, проверка записи и `openMailFromGlobalSearch`. Возвращает `false` для удалённой задачи/заметки/письма; маршрутизатор показывает `NSAlert` «Элемент не найден.». `model.query` и `channelText` не трогаются.
- `SpotlightDeepLinkQueue` (AvedoCore) хранит ссылку до `attach(model:)` при запуске из Spotlight; маршрутизатор создан в делегате и привязывается в `onAppear` окна.
- `--render-dir` не привязывает индексатор: снимки окна не трогают системный индекс.

## Тесты

- `SpotlightPlanTests`: только задачи/заметки/письма, стабильные `id`, домен, фрагменты ≤120 одной строкой, защищённая заметка без тела, письма без темы пропускаются, пустой план.
- `SpotlightDeepLinkTests`: task/note/mail, id с точками/слэшами/двоеточиями, битые и чужие ссылки.
- `SpotlightDeepLinkQueueTests`: ссылка до готовности модели, порядок, очистка.
- `SpotlightOpenTests`: открытие задачи/заметки/письма, письмо с загрузкой `mail-index.json`, удалённая задача/заметка/письмо → `false` и место не меняется, `query`/канал не меняются.
- `SpotlightDeepLinkRouterTests`: закрытое окно (фейковый opener), очередь до привязки модели, повторные ссылки, удалённый элемент и `NSAlert`, битая ссылка не открывает окно.
- `SpotlightIndexerTests`: фейковый индекс — выключенный не трогает систему, включение пересобирает домен, инкрементальные правки и удаления, выключение очищает домен, недоступность и ошибка дают состояние, короткие тексты статусов.
- `PersistPlaceTests`/`PlacePersistTests`: тумблер по умолчанию выключен, переживает перезапуск, в `settings.json` есть только при включении.

## Ограничения

- Реальный CoreSpotlight и Spotlight-переход проверяются только ручным смоуком: в тестах системный индекс не пишется.
- Apple рекомендует именованный индекс для продакшена; по утверждённому плану этапа используется `CSSearchableIndex.default()` с короткими полями. Переход на именованный индекс можно сделать отдельным этапом.
- Закрытое основное окно пересоздаётся публичным `openWindow(id: "main")` из `Window` scene; порядок «окно → элемент/сообщение» проверяется фейковым opener в `SpotlightDeepLinkRouterTests`, а реальный переход — ручным смоуком.
- Индекс пересобирается целиком при старте/включении; при обычных правках — инкрементально.
