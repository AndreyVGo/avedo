# Design: remove-ui-hints

Удалены видимые поясняющие `Text`-абзацы и параметр `hint` у `settingsSection`; подсказка раздела убрана из списка настроек и из `.help` строки сайдбара. `Section.hint` и `WorkColumn.emptyHint` оставлены в модели для совместимости и тестов, но в интерфейсе больше не выводятся. Сокращены пустые состояния в `ContractsView`, `ArtifactsSectionView`, `ArtifactsSpaceView`, `CalendarView`, `NotesView`, `TaskWindowView`, `TasksView`. Инструкция в `?`-поповере модели эмбеддингов сохранена намеренно.
