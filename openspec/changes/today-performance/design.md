# Design: today-performance

`TodayView` вычисляет в `body` один раз: `priorityCards` (если показывать проекты), `openDecisions` (если показывать управление), `meetings`, `unreadLetters(limit: 3)`, `unreadTotal`. Ширина контента передаётся через `GeometryReader` + `TodayWidthPreferenceKey`; состояние хранит только булев `hasWideLayout` (порог `360 + 20 + 280`), чтобы не вызывать повторный рендер при каждом изменении ширины.

`priorityPanel` режет до `priorityLimit = 8`; при скрытых карточках показывает «Ещё N» с `accessibilityIdentifier("today-priority-more")` и `showsAllPriority`, раскрывая список на месте по образцу `decisionsPanel`. `DrawerView.planSection` принимает `limit`; для задач `5`, кнопка «Ещё N» (`day-plan-more`) открывает «Задачи» без нового фильтра.

`FirstFrameProbe` — 1×1 AppKit-представление в overlay `RootView`, только при `AvedoPerf.enabled`; в `draw` один раз пишет `frame.presented <width>x<height>`. Это метка реального кадра для замеров P0.
