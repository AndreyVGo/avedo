# Design: siri-search

## Интент и фраза

`app/Sources/Avedo/AvedoAppIntents.swift`:

- `FindInAvedoIntent: AppIntent` — `title` «Найти в Avedo», `description` «Открыть поиск Avedo с запросом.», `openAppWhenRun = true`, параметр `@Parameter(title: "Запрос") var query: String`. `perform()` через `MainActor.run` кладёт запрос в `SearchRequestBridge.shared` и возвращает `.result()`; сеть и Store не трогаются.
- `AvedoAppShortcuts: AppShortcutsProvider` — `AppShortcut(intent:phrases:shortTitle:systemImageName:)` с фразой `"Найти в \(.applicationName)"`, shortTitle «Найти в Avedo» и `magnifyingglass`. Фраза обязана содержать `.applicationName`.
- `AppShortcuts.strings` в `ru.lproj`/`en.lproj`: ключ `Найти в ${applicationName}` → русская и английская фразы. Заголовки интента и параметра — в `Localizable.strings` (ru/en). Это штатный путь локализации App Shortcuts (не `Localizable.strings`).

## Мост и панель

`app/Sources/AvedoCore/SearchRequest.swift`:

- `SearchRequestBridge` (`@MainActor`) — `submit`, `attach(handler:)`, `detach`, `takePending`, `activate`. Запрос обрезается, хранится в памяти и в `UserDefaults` (`avedo.pendingSearchQuery`); до `attach` он ждёт, после — отдаётся один раз. Повторный `submit` заменяет значение; пустая строка — валидный запрос «открыть пустое поле». Пока `activate` ждёт окно, более новый запрос заменяет предыдущий и отдаётся один раз.
- Мост открывает и активирует основное окно через `MainWindowOpener`, затем вызывает `SearchPanelController.show(query:)`: панель открывается, `session.begin()`, `session.query = query`; если модели ещё нет, запрос ждёт `attach(model:)`. Панель использует `GlobalSearchSession`, поэтому `model.query`, доска и `channelText` не меняются.
- AvedoApp в `onAppear` привязывает мост после `searchPanel.attach(model:)`: `SearchRequestBridge.shared.attach { searchPanel.show(query: $0) }`. `AvedoAppDelegate.init` ставит `SearchRequestBridge.shared.activate = { completion in MainWindowOpener.shared.open(then: completion) }`. Запуск из Shortcuts до готовности модели опирается на `UserDefaults`.

## Закрытое окно

- `app/Sources/Avedo/MainWindowOpener.swift`: единственное основное окно открывается публичным `openWindow(id: "main")` из `Window` scene; `WindowGroup` не используется, поэтому повторный вызов не создаёт дублей. `RootView` передаёт действие через `WindowAccessor`.
- `MainWindowOpener.open(then:)` активирует приложение и вызывает completion только после того, как основное окно стало key. Если панель поиска уже держит key, окно не отбирает его у неё. Есть запасной таймер на случай, когда окно так и не появилось.
- Порядок для URL/интента: мост открывает окно, затем панель; для Spotlight — маршрутизатор открывает окно, затем элемент или `NSAlert` «Элемент не найден.». Поэтому окно не перехватывает key после панели и панель не закрывается.

## Ссылка avedo://search

- `SearchURL.query(from:)`: схема `avedo`, хост `search`, параметр `q` из `URLComponents` (percent-decoding), `nil` для чужих схем/хостов, `""` при отсутствии `q` или пустом значении. Foundation нормализует некорректный процент (`%ZZ` → `%25ZZ`), разбор не падает.
- `Info.plist` получает `CFBundleURLTypes` с именем `com.avedo.mac.search` и схемой `avedo`.
- `AvedoAppDelegate.application(_:open:)` разбирает ссылки и отправляет запрос в мост; основное окно открывает `SearchRequestBridge.activate` до выдачи запроса. Это запасной вход из Shortcuts действием «Открыть URL» и ручной смоук.

## Метаданные App Intents

SwiftPM не запускает `appintentsmetadataprocessor`. `app/scripts/package-avedo.sh` после копирования ресурсов:

1. находит toolchain Xcode (DEVELOPER_DIR, xcode-select, `/Applications/Xcode.app`);
2. собирает список `Sources/Avedo/*.swift` и `*.swiftconstvalues` цели Avedo;
3. берёт SDK, минимальную версию и `DTXcodeBuild` из Info.plist;
4. запускает `appintentsmetadataprocessor --output Contents/Resources --module-name Avedo --target-triple arm64-apple-macos<deployment> ...` до подписи;
5. проверяет `Metadata.appintents/extract.actionsdata`; без него предупреждает, а для `AVEDO_RELEASE=1` завершается ошибкой.

CI добавляет шаг проверки непустого `extract.actionsdata`. Метаданные содержат `FindInAvedoIntent`, параметр `query`, `openAppWhenRun`, провайдер и фразу.

## Тесты

- `SearchURLTests`: percent-encoding (латиница/кириллица), пустой `q`, отсутствие `q`, чужие схемы/хосты, нормализованный битый процент, отсутствие падений.
- `SearchRequestBridgeTests`: запрос до `attach`, одноразовое потребление, повторная замена, пустой запрос, `detach`, `UserDefaults`-очередь при запуске из Shortcuts, ожидание окна через фейковый `activate`, более новый запрос во время открытия окна.
- `SpotlightDeepLinkRouterTests`: закрытое окно (фейковый opener), очередь до привязки модели, повторные ссылки, удалённый элемент и `NSAlert`, битая ссылка не открывает окно.
- Метаданные: `test -s .../Metadata.appintents/extract.actionsdata` в CI и после `package-avedo.sh`.

## Ограничения

- Реальный Siri/Shortcuts не вызывается в тестах; регистрация проверяется вручную в Shortcuts.app и Siri.
- `shortcuts list` не перечисляет App Intents, поэтому наличие метаданных — автоматическая проверка, а появление интента в системе — ручной смоук.
- Без Xcode метаданные не генерируются: dev-сборка предупреждает, release — ошибка.
