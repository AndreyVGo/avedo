# Proposal: today-performance

## Почему

На 2000 задачах «Сегодня» строило `mainColumn` дважды через `ViewThatFits`, пересчитывало срезы по нескольку раз и рисовало все 712 приоритетных карточек; первый экран достигал 1,3–2,4 с после `model.ready`. В правом инспекторе «План дня» тоже показывал все задачи.

## Что меняется

- `TodayView.dashboard` выбирает HStack/VStack по ширине (`GeometryReader` preference + булев порог), без `ViewThatFits`; срезы (`priority`, `decisions`, `meetings`, `letters`, `unreadTotal`) считаются один раз в `body`.
- «Главное на сегодня» показывает первые 8 карточек, полный счётчик остаётся, «Ещё N» раскрывает список на месте (`today-priority-more`).
- `DrawerView.planSection` показывает первые 5 задач, «Ещё N» ведёт в «Задачи» (`day-plan-more`); встречи не ограничиваются.
- Добавлена метка `frame.presented` (первый отрисованный кадр) под `AVEDO_PERF_LOG`.
