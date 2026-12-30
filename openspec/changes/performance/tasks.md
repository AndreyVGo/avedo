# Tasks: performance

- [x] 1. `AvedoCore`: `persist(undoKey:)`, ключ серии и окно 1.75 с в `AvedoModel+Persistence.swift`; схлопывание серии в `rememberUndo`, сброс серии при ручных действиях, `undoGroup`, `undo()`, перезагрузке Store; ключи в `updatePerson`/`updateCompany`/`updateContract` и необязательный `undoKey` в `updateNote`/методах аналитики.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter UndoTests` — новые тесты серии, разных сущностей, паузы, ручного действия, совместной работы кнопки формы и `⌘Z`, лимита стека зелёные.

- [x] 2. `AvedoCore`: `GlobalSearchPrepared` и `GlobalSearchPreparedCache` в `GlobalSearchLexicon.swift`; версии `notesIndexVersion`/`notesLinkVersion` и кэш в `AvedoModel`, захват в `GlobalSearchSnapshot.capture`, сохранение результатов и фонового расчёта; бенчмарк `GlobalSearchBenchmarkTests` и скрипт `app/scripts/search-benchmark.sh`.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter 'GlobalSearchLexiconTests|GlobalSearchTests|GlobalSearchBenchmarkTests'`; `./app/scripts/search-benchmark.sh` печатает время и память 5k/10k.

- [x] 3. `AvedoCore`: отдельный `semanticDebounce` 600 мс в `GlobalSearchSession`, раздельные задачи словесной и смысловой части с проверкой поколения; LRU-кэш на 8 запросов в `AvedoModel.semanticSearch`, сброс при смене индекса/настроек, без кэширования ошибок и пустых векторов.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter 'GlobalSearchTests|EmbeddingModelTests'` — быстрый набор, повтор запроса, устаревший ответ, короткий/пустой запрос, сброс кэша и LRU зелёные.

- [x] 4. Тесты: `StoreBackupServiceTests` без `@MainActor`; `waitUntil` в `AvedoDataTests/TestSupport.swift` ждёт до 15 с без ослабления проверок.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app` — полный параллельный прогон зелёный, включая `MailTaskTests.letterBecomesABoardCardWithoutTheLetterText`.

- [x] 5. OpenSpec: proposal/design/tasks и capability `performance`; `openspec validate --all` и `plutil -lint` ru/en.
  Проверка: `openspec validate performance --strict --no-interactive`; `openspec validate --all`; `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`.

- [ ] 6. Ручной смоук владельца: долго править человека/компанию/проект и убедиться, что один `⌘Z` возвращает состояние до серии, а «Отменить» формы по-прежнему откатывает последнюю запись; в поиске проверить, что смысловая выдача приходит позже словесной и повторный запрос не дёргает сервис эмбеддингов.
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и смотрит формы и панель поиска.
