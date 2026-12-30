# Design: search-coverage

## Модель поиска

`GlobalSearchKind` (`app/Sources/AvedoCore/GlobalSearch.swift`) получает случаи `project`, `company`, `person`. `GlobalSearchSession.groupOrder` — `[.task, .project, .note, .mail, .company, .person, .decision]`. Свойство `supportsSemantic` истинно только для `task`, `note`, `mail`; `merge` пропускает остальные виды, а `GlobalSearchKind(vector:)` по-прежнему знает только три смысловых источника.

`GlobalSearchSnapshot` (`app/Sources/AvedoCore/GlobalSearchLexicon.swift`) хранит `contracts`, `companies`, `people`; `capture` заполняет их с главного актора и добавляет в `GlobalSearchCacheKey` версии `contractsVersion`, `companiesVersion`, `peopleVersion`. `GlobalSearchPreparedCache` не меняется: ключ стал шире, поэтому смена любого справочника пересобирает подготовленный текст. Кэш остаётся в памяти модели и ничего не пишет в Store.

`GlobalSearchPrepared` строит:

- проекты — обход дерева `ContractNode` в глубину: название (trimmed, пустые пропускаются), `kind.title`, имена участников из `companies`/`people` по `entityID` и роли `ProjectRole.title`; excerpt — вид и «Имя — Роль» участников; дубли по `node.id` отбрасываются;
- компании — название, `kind.title`, email, телефон, заметка; excerpt — тип, email, телефон;
- контакты — имя, `kind.title`, email, телефон, заметка и название компании по `companyID`; excerpt — компания, email, телефон.

Чистые `projectHits`/`companyHits`/`personHits` ранжируют по совпадению в названии (ранг 0) и в остальных полях (ранг 1), затем по названию и id; лимит применяется после сортировки. `id` строки — `project:<id>`, `company:<id>`, `person:<id>`.

## Открытие карточек

В `AvedoModel` добавлены `@Published openContractID/openCompanyID/openPersonID` и методы `openContractCard`, `openCompanyCard`, `openPersonCard`, а также `takeOpenContractID/takeOpenCompanyID/takeOpenPersonID`. `openGlobalSearchHit` проверяет существование элемента, вызывает `show(section:)` и выставляет id. `ContractsView`, `CompaniesView`, `PeopleView` забирают id в `onAppear` и `onChange`, открывают существующий `.sheet(item:)` и сбрасывают target в модели. Обычная навигация и локальные `@AvedoState` остаются; `model.query`, `channelText` и доска не трогаются.

## Быстрые действия

`GlobalLink` (`app/Sources/AvedoCore/GlobalLink.swift`) — чистый builder/парсер `avedo://open?kind=...&id=...`. Builder кодирует id по RFC 3986 unreserved (`addingPercentEncoding`), поэтому пробелы, кириллица, `&`, `=`, `#`, `/` не ломают запрос. Парсер принимает только схему `avedo`, хост `open`, известный `kind` и непустой (после trim) `id`; `GlobalLink(hit:)` не строит ссылку для решений. `SearchURL` и `avedo://search` не изменены.

`GlobalSearchSession.createTaskFromQuery()` вызывает `AvedoModel.createTaskFromGlobalSearch`: название обрезается по краям и ограничивается 200 символами, карточка создаётся в колонке `.new`, раздел переключается на «Задачи», задача открывается через `open(id)`. `model.query` и `channelText` не меняются.

В `SearchPanelController` кнопка «Создать задачу» (`search-panel-create-task`) и пункт контекстного меню (`search-panel-create-task-menu`) отключены при пустом запросе; контекстное меню строки содержит «Скопировать ссылку» (`search-panel-copy-link`). Локальный монитор клавиш обрабатывает `⌘C` только когда в поле поиска нет выделенного текста (`NSTextView.selectedRange().length == 0`), и копирует `GlobalLink(hit:)` в `NSPasteboard`. Идентификаторы строк и прежние жесты `↑/↓/Enter/Esc` сохранены; высота панели по-прежнему считается по фактическим группам и строкам.

## Глубокие ссылки

`AvedoAppDelegate.application(_:open:)` сначала пробует `SearchURL.query(from:)` (прежний мост панели), затем `GlobalLink(url:)` и передаёт ссылку в `SpotlightDeepLinkRouter`. `SpotlightDeepLinkTarget` расширен случаями `project/company/person`; `SpotlightDeepLinkRouter` получил `handle(url:)`, `handle(_ link:)` и общий `handle(target:)` с той же очередью до `attach`, тем же `MainWindowOpener` и тем же `NSAlert` «Элемент не найден.». `AvedoModel.openSpotlightTarget` для новых видов проверяет наличие элемента и вызывает `openGlobalSearchHit`; для заметок и писем остаются `openNoteFromGlobalSearch`/`openMailFromGlobalSearch`.

## Проверки

- `env -u DEVELOPER_DIR swift build --package-path app`
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app` (полный параллельный прогон)
- `openspec validate --all`
- `plutil -lint` для ru/en `Localizable.strings`
- `./app/scripts/search-benchmark.sh` для оценки памяти и времени.
