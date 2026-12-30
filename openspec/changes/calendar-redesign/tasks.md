# Tasks: calendar-redesign

- [x] 1. `AvedoCore`: `CalendarWeek.days(containing:calendar:)` и `isWeekend`, форматтеры `AvedoDateText.calendarDayTitle`/`calendarWeekday`/`calendarShortWeekday`, чтение недели в `AvedoModel+Calendar.startCalendarLoad` через `load(days:)` с прежними правилами раздела, доступа и токенов.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel --filter CalendarTests` — 31 тест зелёный, включая `weekDaysStartOnMondayAndCoverSevenDays`, `calendarLoadReadsWholeWeekAndKeepsDaysForDots`, `weekLoadDoesNotReadOutsideCalendarSection`.

- [x] 2. `CalendarView`: тулбар `‹` / «Сегодня» / `›` с датой, днём недели, обновлением и акцентным «Новое событие»; недельная полоса с понедельника, выбранным днём, сегодня и точками; агенда по времени со строкой «Весь день», колонкой времени, карточками с цветом календаря и названием; пустое состояние; сохранены `calendar-checking`, `calendar-disconnected`, `calendar-no-calendars`, `calendar-connect`, `calendar-refresh`, `calendar-open-access-settings`, `calendar-open-accounts`, `calendar-issue`, `calendar-empty`, `calendar-new`, `calendar-event-<id>`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `CalendarView.swift`; `grep -n 'Button("Удалить")' app/Sources/Avedo/CalendarView.swift` не находит постоянной кнопки.

- [x] 3. Удаление события через контекстное меню и меню «⋯» (`EllipsisMenu`) с общим подтверждением; клик по событию открывает редактирование.
  Проверка: просмотр `CalendarView.swift` — `eventMenuItems` вызывается из `.contextMenu` и `EllipsisMenu`, оба ведут к `pendingDelete` и `removeCalendarEvent`; сборка зелёная.

- [x] 4. `RootView` и `Plural`: заголовок раздела «Календарь» показывает «Нет событий» / «1 событие» / «N событий» («No events» / «1 event» / «N events») с `section-count` через существующий `Plural.word`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `RootView.swift` и `AvedoComponents.swift`.

- [x] 5. Локализация ru/en: «Нет событий», «Предыдущий день», «Следующий день», «Действия».
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` отсортированных ключей ru/en пуст.

- [x] 6. OpenSpec change `calendar-redesign`: proposal, design, tasks и дельта `macos-calendar`, без архивации.
  Проверка: `openspec validate calendar-redesign --strict --no-interactive`; `openspec validate --all`.

- [x] 7. Полная сборка и полный прогон тестов без запуска и установки приложения.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel`.

- [ ] 8. Ручной смоук в живом приложении с реальным EventKit: недельная полоса, точки, переходы по дням, «Сегодня», строка «Весь день», клик по событию и удаление через контекстное меню и «⋯» в светлой и тёмной темах.
  Проверка: владелец запускает собранное приложение вручную; агент приложение не запускает и живые EventKit/Calendar не трогает.
