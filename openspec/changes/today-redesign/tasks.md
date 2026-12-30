# Tasks: today-redesign

- [x] 1. `AvedoCore`: чистые методы `todayPriorityCards()`, `todayOpenDecisions(in:)`, `todayUnreadLetters(limit:)`, `AvedoDateText.longDateTitle`; тесты `TodayTests` на исключение закрытых, Q1 без «Вернулась», «Вернулась» без Q1, дубли, отвеченные решения и лимит непрочитанных писем.
  Проверка: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --filter TodayTests` — 4 теста зелёные.

- [x] 2. `TodayView` (`app/Sources/Avedo/TodaySetup.swift`): новая компоновка по макету — «Главное на сегодня», «Ждут ответа», правая колонка «Встречи» и «Почта», пустые панели и колонка не занимают места, адаптивная раскладка, `showManage`/`showProject`, `onAppear` → `loadDayPlan()`; утренняя лента и «Подключите источники» убраны.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `TodaySetup.swift`; `grep -n 'morning-connect\|Подключите источники\|morningBlocks' app/Sources/Avedo/TodaySetup.swift` ничего не находит.

- [x] 3. Шапка `RootView`: для `.today` дата `AvedoDateText.longDateTitle` с заглавной буквой и спокойная кнопка «Обновить» (`morning-refresh`, `controlSize(.small)`) с `loadDayPlan()` и `refreshMorning()`; остальные разделы без изменений.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `RootView.swift`; рендер `today.png`/`today-dark.png`.

- [x] 4. Сайдбар `SidebarView`: «Ждут вас» — компактная строка с шевроном и счётчиком, свёрнута по умолчанию (`@AvedoState waitingExpanded = false`, `sidebar-waiting-toggle`); при раскрытии прежние `waitingRow` с `waiting-<id>`, `.help` и акцентной подложкой выбранной строки.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `SidebarView.swift`.

- [x] 5. Локализация ru/en новых строк «Ждут ответа», «Ещё %d», «Сегодня, %@» с одинаковым набором ключей.
  Проверка: `plutil -lint app/Support/Localization/ru.lproj/Localizable.strings app/Support/Localization/en.lproj/Localizable.strings`; `diff` отсортированных ключей ru/en пуст.

- [x] 6. OpenSpec change `today-redesign`: proposal/design/tasks и дельты `desk-window` и `morning-feed`, без архивации.
  Проверка: `openspec validate today-redesign --strict --no-interactive`; `openspec validate --all`.

- [x] 7. Полная сборка, тесты, упаковка и рендер с временным Store.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app` — полный параллельный прогон зелёный; `./app/scripts/package-avedo.sh`; `./app/.build/Avedo.app/Contents/MacOS/Avedo --render-dir <tmp> --store <tmp>` — `today.png` и `today-dark.png` проверены глазами.

- [ ] 8. Ручной смоук в живом приложении с реальными Mail и Calendar: «Главное на сегодня», «Ждут ответа» и «Ещё N», встречи и непрочитанные письма в правой колонке, «Обновить» в шапке, свёрнутая и раскрытая «Ждут вас» в светлой и тёмной темах.
  Проверка: владелец запускает собранное приложение с реальными почтой и календарём вручную (агент Avedo не запускает и живые Mail/Calendar не трогает).
