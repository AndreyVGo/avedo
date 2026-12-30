# Design: performance

## 1. Схлопывание undo автосохранения

`AvedoModel.persist(undoKey:)` принимает необязательный ключ серии. `updatePerson`, `updateCompany`, `updateContract` передают `person:<id>`, `company:<id>`, `contract:<id>` (или явный `undoKey`); `updateNote`, `updateAnalyticsReport`, `saveAnalyticsChart`, `updateAnalyticsDashboard`, `updateAnalyticsWidget` принимают `undoKey` с дефолтом для единообразного API. Старые сигнатуры сохранены благодаря значению по умолчанию.

`rememberUndo(previous:next:undoKey:)` хранит `undoSeriesKey` и `undoSeriesTime`:

- если ключ совпадает с прошлой серией и `undoNow().timeIntervalSince(undoSeriesTime) <= undoCoalesceWindow` (1.75 с), новый снимок не добавляется, верхний снимок остаётся состоянием до начала серии, время серии продлевается;
- иная сущность, пауза больше окна, ручное действие (`persist()` без ключа), `undoGroup` или `undo()` сбрасывают серию и добавляют обычный шаг;
- лимит `undoLimit = 50` и обрезка стека сохранены; после `reloadFromStore()` стек и серия очищаются.

Формы по-прежнему строят свой `AvedoAutosaveSnapshot` для кнопки «Отменить»: она возвращает предыдущее значение последней записи и не ломает глобальный `⌘Z`. Для заметок и отчётов/диаграмм/дашбордов данные лежат вне `AvedoSnapshot`, поэтому их ключи участвуют в общем API, а локальная отмена формы остаётся их собственным механизмом. `undoNow` и `undoCoalesceWindow` — внутренние поля, в тестах часы подменяются без реальных задержек.

## 2. Нормализация поиска: A против B

Синтетика: 5k/10k записей, доли — карточки 25 %, заметки 25 %, письма 45 %, решения 10 %; тела заметок ~500 символов, письма ~800 символов. Замер на Apple Silicon, сборка с `-O` (сравнительный скрипт) и повторяемый тест `GlobalSearchBenchmarkTests` в debug-сборке.

| Вариант | 5k, холодный | 5k, тёплый avg | 10k, холодный | 10k, тёплый avg | Память |
|---|---:|---:|---:|---:|---:|
| Текущий (`lowercased()` на запрос) | 240 мс | 126 мс | 483 мс | 253 мс | +0 |
| B: `range(of: .caseInsensitive)` без аллокации | 780 мс | 347 мс | 1554 мс | 688 мс | +16 КБ |
| A: предвычисленный нормализованный текст | 239 мс (сборка 75 + поиск 164) | 69 мс | 482 мс (сборка 153 + поиск 329) | 137 мс | +7.5 МБ / +15.1 МБ |

Повторяемый `app/scripts/search-benchmark.sh` (debug-тест, 5k/10k): baseline warm avg 144.8 / 290.1 мс, B 676.6 / 1353.5 мс, A warm avg 64.7 / 129.7 мс, холодный A 422.5 / 843.6 мс (включает сборку), прирост памяти +7.2 / +13.8 МБ.

Вариант B проигрывает текущему в 2.7–3.2 раза по времени и не даёт выигрыша по памяти там, где важна скорость. Вариант A после первой сборки ускоряет тёплый поиск в ~2 раза, поэтому выбран он. Плата — ~1.5 КБ на запись нормализованного текста; кэш строится лениво только при первом поиске и освобождается при инвалидации.

Реализация: `GlobalSearchPrepared` хранит заранее приведённые к нижнему регистру поля и готовые excerpt/displayTitle; `GlobalSearchPreparedCache` (потокобезопасный, в памяти) сравнивает `GlobalSearchCacheKey` из версий `cardsVersion`, `decisionsVersion`, `notesIndexVersion`, `notesLinkVersion` и номер захвата. Сборка идёт в `Task.detached(priority: .utility)` вместе с поиском, главный актор не блокируется. Старый кэш освобождается до сборки нового, устаревший результат с меньшим токеном не перезаписывает новый. В JSON/Store кэш не попадает. `GlobalSearchLexicon.groups` и публичные помощники используют один и тот же подготовленный путь; `GlobalSearchSnapshot` и фоновый расчёт сохранены, публичный инициализатор снимка не изменился.

## 3. Смысловой поиск: debounce и кэш

`GlobalSearchSession` получает два таймера: `debounce` (250 мс) для словесной выдачи и `semanticDebounce` (600 мс) для смысловой; оба параметра инициализатора настраиваются в тестах. Словесная задача публикует выдачу сразу после своей задержки и вычисляет `semanticSearchNotice`/`semanticPending`; смысловая задача ждёт свою задержку, дожидается словесной, проверяет `generation` и `Task.isCancelled` до и после ответа. Короткие/неинформативные запросы смысловую задачу не создают. `waitForSearch()` ждёт обе задачи. Устаревший ответ отбрасывается проверкой поколения.

Кэш живёт в `AvedoModel` (`semanticQueryCache` + порядок LRU, предел 8, ключ `limit|текст`), поэтому переживает пересоздание панели и общий с `hybridSearchNotes`/`hybridSearchMail`. Успешный результат (включая пустой список) сохраняется; `CancellationError`, ошибки сервиса (`semanticNotice`) и пустой вектор не кэшируются. Попадание в кэш очищает `semanticNotice` и обновляет порядок LRU. `clearSemanticSearchCache()` вызывается при смене выбора/настроек эмбеддингов (`embeddingChoiceChanged`), при присвоении `embeddingIndex` (`didSet`) и при `reloadFromStore()`.

## 4. Стабилизация тестов

`StoreBackupServiceTests` больше не помечен `@MainActor`: экспорт/восстановление с `ditto` и файловым вводом-выводом не занимают главный актор, пока `MailTaskTests` ждёт ответ канала. `StoreBackupModelReloadTests` остаётся `@MainActor`, потому что работает с `AvedoModel`. В `AvedoDataTests/TestSupport.swift` срок `waitUntil` увеличен с 5 до 15 с; проверки не ослаблены.

## Проверки

- `env -u DEVELOPER_DIR swift build --package-path app`
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app` — полный параллельный прогон.
- `./app/scripts/search-benchmark.sh` — бенчмарк 5k/10k.
- `openspec validate performance --strict --no-interactive` и `openspec validate --all`.
- `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`.
