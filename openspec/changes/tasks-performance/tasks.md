# Tasks: tasks-performance

- [x] 1. `LazyVStack` в `BoardColumn`.
- [x] 2. Лимит 30 + «Показать ещё N» в `QuadrantWell`, сброс при поиске.
- [x] 3. `ScreenSelection.contains` O(1) через `Set`.
- [x] 4. Локализация «Показать ещё %d» (ru/en), сборка, тесты выбора/«Сегодня»/плана дня.
- [x] 5. Ручная проверка на большом наборе (2000 задач): «Показать ещё 377» → 347; одиночный выбор карточки; drag&drop на «Доске»: задача 00021 `new → back`, «Новые» 353 → 352. Shift-клик через CUA не передаёт модификатор — логика диапазона покрыта `BulkSelectionTests.clickCommandAndShiftStayOnOneKind`.
