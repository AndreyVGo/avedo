# Tasks

## 1. Производный снимок и раздел

- [x] 1.1 В `DeskCore` добавить `ArtifactsSpace.swift`: `ArtifactScope`, `ArtifactTypeFilter`, `ArtifactSpace`, `build(companies:contracts:cards:registry:)`, `entries(for:query:type:)`, `contexts(for:in:)`; ничего не писать в `data/` и реестр. Проверка: тесты `ArtifactsSpaceTests`.
- [x] 1.2 Добавить `Section.artifacts` («Артефакты», метка «Аф») и обновить исчерпывающие `switch`: `DomainModels`, `DeskModel+Selection`, `WindowCounts`, `SidebarView`, `RootView`, `DeskApp`.
- [x] 1.3 В `DeskModel+Artifacts` добавить `artifactSpace`; в `DeskModel.show(section:)` загружать реестр при входе в `.artifacts`.

## 2. Интерфейс

- [x] 2.1 Добавить `ArtifactsSpaceView` (дерево областей 208 pt, плоский список, поиск, фильтр типа, группы дат, контекстное меню, пропавшие файлы, пустые состояния, доступность).
- [x] 2.2 Добавить «Артефакты» в группу «Знания» рядом с «Заметками» и пункт меню «Раздел» с `⌘9`.

## 3. Проверка

- [x] 3.1 Тесты `ArtifactsSpaceTests`: счётчики, компания/проект/задача, вложенные узлы, дубли, поиск, типы, битая ссылка.
- [x] 3.2 `openspec validate macos-artifacts-space --strict --no-interactive` и `openspec validate --all`; полный `swift test` зелёный.
- [x] 3.3 Рендер экрана `artifacts` и проверка дерева/списка в собранном приложении.

## 4. Ревью и рефакторинг

- [x] 4.1 Провести ревью изменений кода и применить обоснованные упрощения без изменения поведения.
- [x] 4.2 Повторно прогнать тесты и рендер после рефакторинга.
