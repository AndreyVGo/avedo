# Tasks: siri-search

- [x] 1. Спайк SwiftPM + App Intents: проверить метаданные после `package-avedo.sh`, найти процессор Xcode, сгенерировать `Metadata.appintents` вручную, убедиться, что в нём есть `FindInAvedoIntent`, параметр, `openAppWhenRun`, провайдер и фраза. Зафиксировать результат в proposal/design.
  Проверка: `app/scripts/package-avedo.sh`; `test -s app/.build/Avedo.app/Contents/Resources/Metadata.appintents/extract.actionsdata`; `python3`/`strings` находит `FindInAvedoIntent` и `Найти в ${applicationName}`.

- [x] 2. `FindInAvedoIntent` (`@Parameter` «Запрос», `openAppWhenRun`) и `AvedoAppShortcuts` с фразой «Найти в Avedo»; `AppShortcuts.strings` ru/en, заголовки в `Localizable.strings`; интент кладёт запрос в мост.
  Проверка: `swift build --package-path app`; `package-avedo.sh` пишет метаданные; просмотр `AvedoAppIntents.swift` и strings.

- [x] 3. Шаг генерации метаданных в `app/scripts/package-avedo.sh` до подписи (toolchain/SDK/const values, `Metadata.appintents`), проверка наличия, ошибка для `AVEDO_RELEASE=1`; шаг проверки в CI.
  Проверка: `app/scripts/package-avedo.sh`; `test -s .../Metadata.appintents/extract.actionsdata`; просмотр `.github/workflows/avedo.yml`.

- [x] 4. `SearchRequestBridge` в `AvedoCore`: очередь до `attach`, одноразовое потребление, повторная замена, пустой запрос, `UserDefaults` для запуска; тесты.
  Проверка: `swift test --package-path app --filter SearchRequestBridgeTests`.

- [x] 5. Панель: `show(query:)` подставляет запрос и фокусирует поле, очередь до `attach(model:)`, повторный вызов обновляет панель, пустой запрос — пустое поле; `model.query`/`channelText` не меняются.
  Проверка: `swift build --package-path app`; просмотр `SearchPanelController.swift`, `AvedoApp.swift`.

- [x] 6. Ссылка `avedo://search?q=...`: `CFBundleURLTypes` в `Info.plist`, `SearchURL.query(from:)` с percent-decoding, пустым/битым запросом, `application(_:open:)` через тот же мост; тесты.
  Проверка: `swift test --package-path app --filter SearchURLTests`; `plutil -lint app/Support/Info.plist`; просмотр `AvedoApp.swift`.

- [x] 7. Полный прогон и OpenSpec без архивации.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`; `openspec validate siri-search --strict --no-interactive`; `openspec validate --all`; `plutil -lint` strings; `package-avedo.sh` и наличие `Metadata.appintents`.

- [x] 8. Закрытое основное окно: `MainWindowOpener` с публичным `openWindow(id: "main")`, `WindowAccessor` в `RootView`, мост открывает окно до выдачи запроса, повторный запрос обновляет панель, фокус после URL/Siri/Spotlight; тесты моста и маршрутизатора.
  Проверка: `swift test --package-path app --filter 'SearchRequestBridgeTests|SpotlightDeepLinkRouterTests'`; просмотр `MainWindowOpener.swift`, `SearchPanelController.swift`, `AvedoApp.swift`, `RootView.swift`.

- [ ] 9. Ручной смоук Siri/Shortcuts: собрать приложение, открыть Shortcuts.app, найти «Найти в Avedo», выполнить с запросом — Avedo открывается, панель поиска показывает запрос; повторить с другим запросом; закрыть основное окно и повторить — окно открывается один раз, панель получает фокус; проверить фразу Siri и `avedo://search?q=...` действием «Открыть URL».
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и проверяет Shortcuts/Siri/URL.
