# Proposal: tasks-performance

## Почему

На 2000 задачах «Задачи» переключались 2,26 с, первый кадр при старте — 3,8 с: `BoardColumn` и `QuadrantWell` строили все карточки через обычный `VStack` + `ForEach`, а `ScreenSelection.contains` искал линейно по массиву на каждую карточку.

## Что меняется

- `BoardColumn` использует `LazyVStack` внутри существующего вертикального `ScrollView`.
- `QuadrantWell` показывает 30 карточек и кнопку «Показать ещё N» (`matrix-more-<quadrant>`); счётчик полный, лимит локальный, сбрасывается при поиске.
- `ScreenSelection` хранит `Set` для O(1) `contains`, не меняя `ids`, `anchorID`, семантику выбора и shift-диапазон.
- Модель, `visibleIDs`, `selectAllVisible`, `moveSelection`, `setSelectionQuadrant` не меняются.
