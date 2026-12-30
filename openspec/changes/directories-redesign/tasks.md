# Tasks: directories-redesign

- [x] 1. `AvedoCore`: расширить поиск `contractPage`, `companyPage`, `personPage`; добавить `contractArtifactCount(_:)` и `isPersonInContacts(_:)` без изменения формата хранения.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter ContractsTests|DirectoryPagingTests|ContactsTests` — новые тесты `projectArtifactsCountAndSearchCoverChildren`, `directorySearchCoversPeopleProjectsAndContactFields`, `personContactsPresenceFollowsMapping` зелёные.

- [x] 2. Общие компоненты `DirectoryRedesign.swift`: `DirectorySearchField`, `DirectoryTag`, `DirectoryCountText`, `DirectoryTitleField`; состояние экранов через `@AvedoState`, без `@State` и без правки `AvedoComponents.swift`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `DirectoryRedesign.swift` и `grep -n '@State ' app/Sources/Avedo/{ContractsView,CompaniesView,PeopleView,DirectoryRedesign}.swift` не находит новых `@State`.

- [x] 3. «Проекты»: поиск, колонки «Проект / Участники / Документы / Эпики / Артефакты», карточка поверх списка в две колонки (участники с ролями, артефакты, документы, эпики), редактируемое название с автосохранением, свёрнутые формы добавления документов и эпиков, пустые состояния без подсказок; сохранены `contract-*`, `contract-page-*`, `contract-node-*`, `project-participants-*`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `ContractsView.swift`; `grep -n 'contract-page-name\\|contract-add-document\\|epic-add\\|contract-artifacts-target' app/Sources/Avedo/ContractsView.swift` находит сохранённые идентификаторы.

- [x] 4. «Компании»: поиск, сегментированный фильтр типов со счётчиками, колонки «Компания / Тип / Контакты / Люди / Проекты», карточка-страница с редактируемым названием, полями и панелями людей и проектов рядом, пустые состояния без подсказок; сохранены `companies-filter`, `company-add`, `company-*`, `company-page-*`, `company-form-*`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `CompaniesView.swift`; `grep -n 'companies-filter\\|company-add\\|company-page-name\\|company-page-title' app/Sources/Avedo/CompaniesView.swift` находит идентификаторы.

- [x] 5. «Контакты»: поиск, поповер фильтра типов со счётчиками и галочкой, колонки «Имя / Тип / Компания / Контакты / Задачи» с «—» вместо нуля, тихий статус синхронизации в тулбаре (успех/синхронизация/ошибка с повтором), карточка-страница с редактируемым именем, строкой «В Контактах» / «Нет в Контактах», панелями задач и проектов компании; сохранены `people-filter`, `person-add`, `person-*`, `people-contacts-*`, `customer-page-*`, `customer-card-*`, `person-page-*`, `person-form-*`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `PeopleView.swift`; `grep -n 'people-filter\\|person-add\\|person-page-contacts\\|people-contacts-retry\\|people-contacts-status' app/Sources/Avedo/PeopleView.swift` находит идентификаторы.

- [x] 6. Локализация ru/en: новые строки перечислены в отчёте; файлы `Localizable.strings`, `RootView.swift`, `AvedoComponents.swift` в этой задаче не редактировались (изменения в рабочем дереве принадлежат параллельным задачам).
  Проверка: просмотр изменённых файлов задачи (`ContractsView.swift`, `CompaniesView.swift`, `PeopleView.swift`, `DirectoryRedesign.swift`, `AvedoModel+Directories.swift`, `AvedoModel+Contacts.swift`, тесты и OpenSpec) — среди них нет `Localizable.strings`, `RootView.swift`, `AvedoComponents.swift`.

- [x] 7. OpenSpec change `directories-redesign`: proposal, design, tasks и дельта `specs/directories-redesign/spec.md`, без архивации.
  Проверка: `openspec validate directories-redesign --strict --no-interactive`; `openspec validate --all`.

- [x] 8. Полная сборка и полный прогон тестов без запуска и установки приложения.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel`.

- [ ] 9. Ручной смоук в живом окне Avedo: три раздела, поиск, фильтры, карточки, сворачиваемые формы, строка «В Контактах», статус синхронизации, светлая и тёмная темы.
  Проверка: владелец запускает собранное приложение вручную; агент приложение не запускает и Store владельца не читает.
