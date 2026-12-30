# Design: calendar-activation-refresh

## Причина

`EventKitCalendarStore` создавал `EKEventStore` до системного запроса доступа и переиспользовал его после выдачи разрешения. На macOS обновление прав TCC не всегда сразу видно уже созданному экземпляру, а `AvedoModel` не перечитывал календарь при возврате в приложение — окно держало старый `calendarIssue == .denied` до перезапуска.

## Решение

- `EventKitCalendarStore.requestAccess` после `granted == true` вызывает `resetStore()` (отписывает наблюдателя и обнуляет `eventStore`) и `invalidateCache()`; следующий `loadFull` создаёт свежий `EKEventStore`.
- `load` запоминает `lastAuthorization`; если статус изменился между вызовами, сбрасывает старый store и кеш, чтобы изменения в системных настройках подхватывались без перезапуска.
- `AvedoModel.notifyCalendarAppBecameActive()` вызывается из наблюдателя `didBecomeActive` в `AvedoApp`. Он читает календарь с `requestsAccess: false` только если открыт «Календарь», «Настройки» или уже была ошибка (`calendarIssue != nil`), поэтому не нарушает правило «календарь молчит в постороннем разделе» и не показывает системный диалог.
- `todayMeetingEntries()` отдаёт встречи сегодняшнего дня из `calendarDays`/`calendarLink` без нового чтения; `TodayView` использует его вместо `dayPlan().meetings`.

## Проверки

- `CalendarTests`: активация после `denied → full` подключает календарь без `requestsAccess == true`; в разделе «Сегодня» без ошибки активация не читает календарь.
- Полный `swift test --package-path app` и `openspec validate --all`.
