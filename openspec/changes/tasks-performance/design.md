# Design: tasks-performance

`BoardColumn` заменяет `VStack(spacing: 8)` на `LazyVStack(spacing: 8)`; внешний `ScrollView(.vertical)` в `TasksView` сохраняется, поэтому lazy-контейнер получает видимую область. `QuadrantWell` не имеет своего `ScrollView` (MatrixView), поэтому в нём лимит `visibleLimit = 30` (`pageSize = 30`), `shown = cards.prefix(visibleLimit)`, кнопка увеличивает лимит на 30; `onChange(of: model.query)` сбрасывает лимит.

`ScreenSelection` получает `private let idSet: Set<String>` в `init`; `contains` использует его. Поскольку `ids` меняется только через новые значения `ScreenSelection(...)`, индекс всегда согласован; `Equatable` включает `idSet`, но он производный от `ids`.
