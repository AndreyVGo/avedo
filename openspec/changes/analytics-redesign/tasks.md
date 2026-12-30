# Tasks: analytics-redesign

- [x] 1. `AnalyticsReportsView`: тулбар с сегментом «Отчёты / Дашборды», поиском и кнопкой создания; рабочая область в рамке с постоянным списком слева и содержимым справа; выбор активного отчёта и дашборда; пустые состояния «Пока пусто.» и «Ничего не найдено.».
  Проверка: просмотр `app/Sources/Avedo/AnalyticsReportsView.swift`; `env -u DEVELOPER_DIR swift build --package-path app`; наличие `analytics-mode`, `analytics-search`, `analytics-add`, `analytics-reports`, `analytics-dashboards`.

- [x] 2. `AnalyticsReportView`: шапка с названием, чипом источника, «Изменить» и меню «⋯»; вкладки «Таблица | Диаграммы»; таблица с закреплённой шапкой, сортировкой кликом, числами справа, собственной прокруткой и футером; блок диаграмм с прежними типами.
  Проверка: просмотр `app/Sources/Avedo/AnalyticsReportView.swift`; сборка зелёная; `grep -n 'pinnedViews' app/Sources/Avedo/AnalyticsTableParts.swift` находит закреплённую шапку.

- [x] 3. `AnalyticsChartView` и `AnalyticsTableParts.swift`: карточка диаграммы показывает тип; общие геометрия, выравнивание, пустые состояния, склонения, рамка карточек и таблица с закреплённой шапкой переиспользуются отчётом, превью и виджетами.
  Проверка: просмотр `AnalyticsChartView.swift`, `AnalyticsTableParts.swift`; сборка зелёная.

- [x] 4. `AnalyticsDashboardsView` и `AnalyticsWidgetCard`: канвас в рабочей области, меню дашборда, сетка, пустое состояние «Пока пусто.», лист выбора виджета по разделам «Отчёты» и «Диаграммы»; в режиме «Править» встроенные ручки ширины, высоты, порядка, дублирования и удаления с вызовом существующих методов модели.
  Проверка: просмотр `AnalyticsDashboardsView.swift` и `AnalyticsWidgetCard.swift`; сборка зелёная; существующий тест `AnalyticsWidgetPickerTargetTests` зелёный.

- [x] 5. `AnalyticsReportEditor`: выбранные колонки с `↑` / `↓` / «Убрать» и добавлением из оставшихся, условия, сортировка, живое превью таблицы; автосохранение, проверка и отмена сохранены.
  Проверка: просмотр `AnalyticsReportEditor.swift`; сборка зелёная; тесты `AnalyticsDraftTests` и `AnalyticsReportsTests` зелёные.

- [x] 6. OpenSpec change `analytics-redesign`: proposal, design, tasks и дельты `analytics-reports` и `analytics-dashboards`, без архивации.
  Проверка: `openspec validate analytics-redesign --strict --no-interactive`; `openspec validate --all`.

- [x] 7. Полная сборка и прогон тестов без запуска и установки приложения.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app` — Build complete; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel` — 932 теста в 85 наборах зелёные; `--filter Analytics` — 184 теста в 12 наборах зелёные.

- [ ] 8. Ручной смоук в живом приложении: постоянный список, поиск, вкладки отчёта, сортировка и прокрутка таблицы, диаграммы, дашборд в режиме «Править», пикер виджетов и редактор колонок с превью в светлой и тёмной темах.
  Проверка: владелец запускает собранное приложение вручную; агент приложение не запускает.
