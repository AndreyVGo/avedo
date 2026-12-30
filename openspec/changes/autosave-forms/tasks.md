# Tasks: autosave-forms

- [x] 1. `AvedoCore`: общий `AvedoAutosave` (взвод, досохранение, отмена, ожидание), `AnalyticsReport.sameContent(as:)` без штампа времени и публичная проверка участников `cleanedProjectParticipants`; тесты на отложенную запись, досохранение, отмену и сравнение отчёта.
  Проверка: `swift test --package-path app --filter 'AvedoAutosaveTests|AnalyticsModelTests'` — 6 тестов автозахвата и сравнение содержимого зелёные.

- [x] 2. Редакторы «Статистики»: убрать «Сохранить» из редакторов диаграммы, отчёта и названия дашборда; автосохранение через 600 мс (`saveAnalyticsChart`, `updateAnalyticsReport`, `updateAnalyticsDashboard`) только при непустом названии (у отчёта — и заполненных условиях); «Закрыть» досохраняет и закрывает лист; автосохранение окно не закрывает.
  Проверка: `swift build --package-path app`; просмотр `AnalyticsChartEditor.swift`, `AnalyticsReportEditor.swift`, `AnalyticsDashboardsView.swift`; `grep -n '"Сохранить"' app/Sources` не находит кнопок.

- [x] 3. Страница проекта: убрать «Сохранить» и подсказки; автосохранение `updateContract` через 600 мс при непустом названии и участниках, прошедших проверку; недописанное не затирает; «Закрыть» досохраняет.
  Проверка: `swift build --package-path app`; просмотр `ContractsView.swift`; `swift test --package-path app --filter ContractsTests` — прежние правила проекта и участников зелёные.

- [x] 4. Люди и компании: у существующих записей автосохранение `updatePerson`/`updateCompany` через 600 мс при валидных полях, кнопка «Закрыть»; у новых остаётся явная «Добавить»; ошибки почты и телефона не пишут.
  Проверка: `swift build --package-path app`; просмотр `PeopleView.swift`, `CompaniesView.swift`; `swift test --package-path app --filter 'PeopleTests|CompaniesTests|AvedoValidationTests'`.

- [x] 5. Правка заметки: убрать «Сохранить» и «Отмена»; автосохранение через 800 мс через `updateNote`; пустой заголовок не сохраняется; записи не идут параллельно (`editSaving` + отложенный повтор последнего состояния); лист не закрывается при автосохранении; «Закрыть» досохраняет; ошибка видна в листе; создание заметки остаётся явным.
  Проверка: `swift build --package-path app`; просмотр `NotesView.swift`; `swift test --package-path app --filter NotesTests`.

- [x] 6. Локализация ru/en: новые строки («Добавить компанию»), удалены осиротевшие «Сохранить», «Сохранить изменения…», «Изменений нет», «Сохранить человека/компанию/название»; «Сохранить вложение…» осталось. Идентификаторы `*-save` заменены на `*-close`/`*-add`.
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` ключей ru/en пуст; `grep -rn '"Сохранить"' app/Sources` находит только вложение.

- [x] 7. Полный прогон и OpenSpec без архивации.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`; `openspec validate autosave-forms --strict --no-interactive`; `openspec validate --all`.

- [ ] 8. Ручной смоук владельца: открыть редакторы, страницы и листы, изменить название/поле, подождать и убедиться, что данные уже в файле и в списке; закрыть без «Сохранить»; проверить, что «Добавить», «Создать» и «Сохранить вложение…» остались явными.
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и смотрит формы.
