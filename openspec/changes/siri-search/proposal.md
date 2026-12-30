# Proposal: siri-search

## Почему

Панель поиска Avedo открывается по `⌘K` и из Spotlight, но из Siri и Shortcuts её не вызвать. Нужна команда «Найти в Avedo»: голосом или готовым shortcut задать запрос и сразу увидеть панель с ним. Поиск остаётся локальным, ничего не пишет в Store и не меняет `model.query`.

## Спайк SwiftPM + App Intents

- `swift build` и прежний `package-avedo.sh` **не создавали** `Metadata.appintents`: SwiftPM компилирует `@AppIntent` (появляется `AvedoAppIntents.swiftconstvalues`), но не запускает штатный `appintentsmetadataprocessor` Xcode.
- Процессор можно запустить вручную из toolchain Xcode. С источниками `Sources/Avedo` и `.swiftconstvalues` цели он пишет `Metadata.appintents/{version.json, extract.actionsdata}`; в метаданных есть `FindInAvedoIntent`, параметр `query`, `openAppWhenRun: true`, провайдер `AvedoAppShortcuts`, фраза `Найти в ${applicationName}` и shortTitle.
- Шаг добавлен в `app/scripts/package-avedo.sh` до подписи; собранный `.app` содержит `Contents/Resources/Metadata.appintents`, подпись проверяется. Без Xcode/процессора скрипт предупреждает, а `AVEDO_RELEASE=1` завершается ошибкой, чтобы не выпустить сборку без Shortcuts.
- `shortcuts list` перечисляет пользовательские shortcuts, а не App Intents, поэтому регистрацию в Shortcuts.app/Siri проверяет ручной смоук; тест проверяет наличие `extract.actionsdata` в бандле.

## Что меняется

- `FindInAvedoIntent` (`AppIntent`, параметр «Запрос», `openAppWhenRun`) кладёт запрос в `SearchRequestBridge` и открывает приложение. `AvedoAppShortcuts` объявляет фразу «Найти в Avedo»; английский вариант — в `AppShortcuts.strings` (ru/en), заголовки интента — в `Localizable.strings`.
- `SearchRequestBridge` в `AvedoCore`: запрос ждёт до `attach` панели (и в `UserDefaults` на случай запуска из Shortcuts), потребляется один раз, повторный вызов заменяет запрос, пустой запрос открывает пустое поле. Панель `SearchPanelController` получает `show(query:)` и очередь до `attach(model:)`; `model.query`/`channelText` не трогаются.
- Дополнительный вход `avedo://search?q=...` (`CFBundleURLTypes` + `application(_:open:)`) использует тот же мост: percent-encoding, пустой `q`, отсутствие `q` и чужие ссылки; полезен как запасной путь из Shortcuts действием «Открыть URL».
- CI проверяет `Metadata.appintents/extract.actionsdata` в собранном бандле.

## Что остаётся за границей

- Встроенный Siri-интерфейс и диалоги не обещаются: Siri/Shortcuts вызывают интент, дальше открывается панель Avedo. App Intents extension, App Entities и Siri-фразы с параметрами не добавляются.
- Сеть, Store и системный индекс не меняются; реальный вызов Siri в тестах не выполняется.
- Без Xcode (только Command Line Tools) метаданные App Intents не генерируются: dev-сборка предупреждает, release-сборка падает. Ручной смоук Shortcuts/Siri остаётся за владельцем.
