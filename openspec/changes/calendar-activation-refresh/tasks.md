# Tasks: calendar-activation-refresh

- [x] 1. `EventKitCalendarStore`: сброс `EKEventStore` и кеша после выдачи доступа и при изменении `authorizationStatus`.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`.

- [x] 2. `AvedoModel.notifyCalendarAppBecameActive()` и вызов из `AvedoApp` на `didBecomeActive`; чтение без нового запроса доступа только для «Календаря», «Настроек» или прошлой ошибки.
  Проверка: `CalendarTests.activationRecheckConnectsAfterPermissionIsGrantedWithoutPrompting`, `activationDoesNotReadCalendarInUnrelatedIdleSection`.

- [x] 3. Встречи «Сегодня» из уже загруженного календаря: `todayMeetingEntries()` и использование в `TodayView`.
  Проверка: сборка и полный `swift test --package-path app`.

- [x] 4. OpenSpec change и дельта `macos-calendar`.
  Проверка: `openspec validate --all`.

- [ ] 5. Ручной смоук в живом приложении: выдать/сменить доступ к календарю в системных настройках, вернуться в Avedo без перезапуска — раздел и «Сегодня» подхватывают события.
  Проверка: владелец проверяет вручную; агент живые настройки доступа не меняет.
