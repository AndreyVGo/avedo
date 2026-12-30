# Design: calendar-redesign

## Модель и данные

- `AvedoCore/Calendar.swift` получает `CalendarWeek.days(containing:calendar:)` — семь start-of-day дат с понедельника по воскресенье и `isWeekend(_:calendar:)` для субботы и воскресенья. Правило понедельника не зависит от системного `firstWeekday`.
- `AvedoDateText` получает форматтеры выбранного дня: длинная дата «29 декабря 2026», день недели «вторник» и короткое имя для полосы «вт» / «Tue». В русской локали дата идёт без суффикса «г.», как в макете.
- `AvedoModel+Calendar.startCalendarLoad` передаёт в существующий `CalendarStoring.load(days:)` семь дней недели выбранного `calendarDay` вместо одного дня. Токен и `CalendarLoadOrigin` прежние: ответ применяется только пока открыт раздел, `requestsAccess` остаётся прежним (`true` только у явных действий раздела и проверки), `loadDayPlan` по-прежнему читает диапазон без запроса доступа. `applyCalendarLoad` запоминает все пришедшие дни через `rememberCalendarDays`, поэтому точки недели и агенда видят один и тот же снимок.
- `EventKitCalendarStore` не меняется: его `load(days:)` уже читает диапазон `first...last` и возвращает снимок каждого дня; кеш и сброс после смены разрешения работают как прежде.

## Интерфейс

- `CalendarView.connected` — вертикальная компоновка с горизонтальным отступом `AvedoSpacing.page`: тулбар, возможная плашка `calendar-issue`, недельная полоса, разделитель и прокручиваемая агенда.
- Тулбар: группа навигации `‹` / «Сегодня» / `›`, дата и день недели (`calendar-day`), справа кнопка обновления (`calendar-refresh`) и акцентная `borderedProminent` кнопка «Новое событие» (`calendar-new`). Кнопки дня вызывают `showCalendar(day:)`, «Сегодня» — текущую дату, обновление — `loadCalendar()`.
- Недельная полоса: семь одинаковых ячеек `Button(.plain)` с коротким днём недели, числом, точками первых трёх событий (цвет по календарю). Выбранный день получает акцентную подложку и рамку, сегодняшнее число — accent-цвет, выходные — secondary; клик вызывает `showCalendar(day:)`.
- Агенда: отдельная строка «Весь день» с чипами в `CalendarFlowLayout` (перенос по ширине), ниже строки по времени. Колонка времени шириной 86 pt показывает начало и конец; карточка — цветная полоса слева, точка и название календаря, заголовок 13 semibold на `controlBackgroundColor` со скруглением 9 и тонкой рамкой. Клик открывает `editCalendarEvent(id)`. Пустой день — иконка и «На этот день событий нет» (`calendar-empty`).
- Удаление: контекстное меню карточки и чипа и меню «⋯» (`EllipsisMenu`, идентификатор `calendar-menu-<id>`) содержат «Изменить» и destructive «Удалить»; «Удалить» выставляет `pendingDelete` в `@AvedoState`, подтверждение остаётся общим `confirmationDialog` «Удалить событие?» с вызовом `removeCalendarEvent(id)`. Постоянной кнопки «Удалить» нет.
- Переиспользованы существующие компоненты: `AvedoPlaceholder`, `AvedoSpacing`, `EllipsisMenu`, `Plural` (добавлена форма `events`), `AvedoDateText`, `CalendarDayCache` и `CalendarStoring.load(days:)`. Общий `CalendarFlowLayout` живёт приватно рядом с единственным потребителем — `CalendarView`.

## Заголовок и локализация

- `RootView` для `.calendar` берёт `WindowCounts.header(model)` и показывает `Plural.events(count)` с `section-count`: «Нет событий» / «1 событие» / «2 события» / «5 событий», в английской локали «No events» / «1 event» / «N events». Склонение использует существующий `Plural.word`, поэтому правила для 11–14 и окончаний не дублируются.
- В `ru` и `en` добавлены «Нет событий», «Предыдущий день», «Следующий день», «Действия»; «Без названия», «Календарь», «Изменить», «Удалить», «Удалить событие?», «Весь день», «Новое событие», «На этот день событий нет» уже были и переиспользованы.

## Проверки

- `env -u DEVELOPER_DIR swift build --package-path app`.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app --no-parallel` (включая новые тесты `CalendarTests`).
- `openspec validate calendar-redesign --strict --no-interactive` и `openspec validate --all`.
- Живой смоук с EventKit и Calendar.app — вручную владельцем, агент живые календари не трогает.
