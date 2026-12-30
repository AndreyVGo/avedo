# Tasks: autosave-feedback

- [x] 1. `AvedoCore`: состояние `AvedoAutosaveState`, исход записи `AvedoAutosaveOutcome`, снимок отмены `AvedoAutosaveSnapshot`, новые `schedule`/`flush`/`undo`/`clearUndo` при сохранении старого API; общий статус `AvedoAutosaveFeedback` в `Avedo`.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter AvedoAutosaveTests` — прежние и новые тесты состояния, отказа, закрытия и отмены зелёные.

- [x] 2. Редакторы «Статистики»: диаграмма, отчёт и название дашборда показывают статус, не закрываются с недопустимым названием или условиями, отменяют последнюю запись через снимок `AnalyticsReport.sameContent(as:)`/`Equatable`; «Закрыть» досохраняет.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `AnalyticsChartEditor.swift`, `AnalyticsReportEditor.swift`, `AnalyticsDashboardsView.swift`; `grep -n 'analytics-.*-auto' app/Sources/Avedo` находит статус, причину и отмену.

- [x] 3. Страница проекта, страницы и листы человека и компании: статус и отмена для `updateContract`/`updatePerson`/`updateCompany`; «Закрыть» не закрывает при пустом названии, недопустимой почте или телефоне, не выбранном участнике; у новых записей «Добавить» остаётся явной.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `ContractsView.swift`, `PeopleView.swift`, `CompaniesView.swift`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter 'PeopleTests|CompaniesTests|ContractsTests|AvedoValidationTests'`.

- [x] 4. Правка заметки: статус `notes-auto-status`, причина `notes-auto-error`, отмена `notes-auto-undo`; пустой заголовок не закрывает лист; ошибка записи видна; отмена пишет предыдущее сохранённое состояние без нового шага отмены; очередь записей не ломается.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `NotesView.swift`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter NotesTests`.

- [x] 5. Локализация ru/en: статусы «Сохранение…», «Сохранено», «Не сохранено», причины «Впишите название.», «Заполните условия.», «Выберите участников проекта.», «Не удалось отменить.»; осиротевших «Сохранить» нет.
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` набора ключей ru/en пуст; `grep -rn '"Сохранить"' app/Sources` находит только вложение.

- [x] 6. Полный прогон тестов и OpenSpec без архивации.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`; `openspec validate autosave-feedback --strict --no-interactive`; `openspec validate --all`.

- [ ] 7. Ручной смоук владельца: изменить название/поле/заметку и увидеть «Сохранение…» → «Сохранено»; стереть обязательное поле и убедиться, что «Закрыть» не закрывает форму и показывает причину; нажать «Отменить» и увидеть прежнее значение; проверить, что «Добавить», «Создать» и «Сохранить вложение…» остались явными.
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и смотрит формы.
