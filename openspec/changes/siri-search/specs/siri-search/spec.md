# Spec Delta

## Purpose

Avedo принимает запрос «Найти в Avedo» из Siri и Shortcuts через публичный App Intents и открывает панель поиска с этим запросом. Дополнительно работает ссылка `avedo://search?q=...`. Поиск локальный: сеть, Store и `model.query` не трогаются.

## ADDED Requirements

### Requirement: Интент «Найти в Avedo»

Приложение SHALL объявлять `AppIntent` «Найти в Avedo» с параметром «Запрос» и `openAppWhenRun`, который передаёт запрос в мост поиска и открывает приложение. `AppShortcutsProvider` SHALL объявлять фразу «Найти в Avedo» с токеном имени приложения и разумный английский вариант через `AppShortcuts.strings` (ru/en). Заголовки интента, параметра и shortTitle SHALL быть локализованы в `Localizable.strings`. `perform()` MUST NOT обращаться к сети, Store и системному индексу.

#### Scenario: Shortcut с запросом

- **WHEN** владелец запускает shortcut «Найти в Avedo» с запросом «договор»
- **THEN** приложение открывается, а панель поиска показывает запрос «договор»

#### Scenario: Без сети и Store

- **WHEN** интент выполняется
- **THEN** сеть, файлы стола и системный индекс не меняются

### Requirement: Мост запроса и панель

Запрос из интента SHALL попадать в мост `SearchRequestBridge`: до готовности панели он SHALL ждать в очереди (в памяти и в `UserDefaults` для запуска из Shortcuts), после `attach` — отдаваться один раз. Перед выдачей запроса мост SHALL открыть и активировать основное окно, если оно закрыто, и только после этого показать панель; пока окно открывается, более новый запрос SHALL заменять предыдущий, а повторный вызов при открытой панели SHALL заменять запрос и обновлять панель. Пустой запрос SHALL открывать панель с пустым полем. Панель SHALL фокусировать поле и использовать `GlobalSearchSession`; поиск MUST NOT менять `model.query` и `channelText` и MUST NOT запускать старый inline-поиск.

#### Scenario: До готовности модели

- **WHEN** ссылка приходит до привязки панели
- **THEN** запрос ждёт и открывается один раз после `attach`

#### Scenario: Повторный запрос

- **WHEN** владелец снова вызывает «Найти в Avedo» с другим запросом
- **THEN** панель обновляется на новый запрос, а предыдущий не остаётся в очереди

#### Scenario: Основное окно не фильтруется

- **WHEN** панель открыта с запросом из Siri
- **THEN** задачи, доска и `channelText` основного окна остаются прежними

#### Scenario: Закрытое основное окно

- **WHEN** владелец закрыл основное окно Avedo и снова вызывает «Найти в Avedo» или открывает `avedo://search?q=...`
- **THEN** Avedo открывает единственное основное окно, затем панель с запросом и фокусом в поле, не создавая второе окно

### Requirement: Ссылка avedo://search

Приложение SHALL принимать `avedo://search?q=...`: схема `avedo`, хост `search`, запрос из параметра `q` с percent-decoding. Пустой или отсутствующий `q` SHALL открывать панель с пустым полем; чужая схема или хост MUST NOT открывать поиск; битая ссылка MUST NOT ронять приложение. Ссылка SHALL идти через тот же мост, открывать и активировать основное окно, если оно закрыто, и только затем показывать панель.

#### Scenario: Запрос с кириллицей

- **WHEN** открыта ссылка `avedo://search?q=%D0%BF%D0%BB%D0%B0%D0%BD`
- **THEN** панель открывается с запросом «план»

#### Scenario: Чужая ссылка

- **WHEN** открыта ссылка `https://search?q=x` или `avedo://other?q=x`
- **THEN** панель поиска не открывается

### Requirement: Метаданные App Intents в сборке

SwiftPM MUST NOT считаться источником `Metadata.appintents`: скрипт `app/scripts/package-avedo.sh` SHALL запускать `appintentsmetadataprocessor` Xcode для цели `Avedo` до подписи и класть `Metadata.appintents` в `Contents/Resources`. Собранный бандл SHALL содержать `extract.actionsdata` с интентом и фразой. Если процессор недоступен, dev-сборка SHALL предупреждать, а `AVEDO_RELEASE=1` SHALL завершаться ошибкой; CI SHALL проверять непустой `extract.actionsdata`. Подпись бандла MUST оставаться валидной.

#### Scenario: Пакет с метаданными

- **WHEN** сборка выполняется на машине с Xcode
- **THEN** в `Avedo.app/Contents/Resources/Metadata.appintents` есть `extract.actionsdata` с `FindInAvedoIntent`, а `codesign --verify` проходит

#### Scenario: Нет Xcode

- **WHEN** доступны только Command Line Tools
- **THEN** dev-сборка предупреждает об отсутствии App Intents, а release-сборка не выпускается без метаданных
