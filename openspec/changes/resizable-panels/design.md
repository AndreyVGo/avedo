# Design: resizable-panels

## Компоненты

`PanelResizer` — невидимая зона шириной 7 pt с видимой линией 1 pt и акцентной подсветкой при наведении; курсор `resizeLeftRight`; `DragGesture` в глобальных координатах передаёт смещение в `RootView`.

`RootView` хранит ширины в `@AppStorage("avedo.sidebar.width")` (248) и `@AppStorage("avedo.drawer.width")` (360). При каждом изменении размера ширины ограничиваются диапазонами и доступной шириной окна (`windowWidth - другие панели - 400`). `SidebarView` больше не задаёт фиксированную ширину; `DrawerView` получает ширину от `RootView`.

## Проверки

Сборка, тесты, `openspec validate --all`, живой смотр и перетаскивание обеих границ.
