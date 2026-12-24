# Design: ux-p1-readability

## Заголовок раздела

`RootView.sectionHeader` выводит название раздела цветом `.primary` и одну строку `WindowCounts.phrase(count)`; отдельная крупная цифра и цвет раздела убраны.

## Сегодня

`TodayView.morningFeed` собирает данные из `model.morningBlocks()`:

- `priority` и `closed` объединяются в главную карточку «Главное на сегодня»;
- остальные блоки показываются, только если у них есть `titles`; заголовок и статус капитализируются для отображения;
- блоки в состоянии `.disconnected` собираются в одну карточку «Подключите источники» с кнопками, ведущими в `.mail`, `.calendar`, `.analytics`.

Модель `MorningFeed` и её тесты не меняются.

## Доска и виды задач

`taskLayoutControls` перенесены из `RootView.panel` в `detail` секции `.tasks` (под заголовок и `SearchHits`) с горизонтальным отступом страницы; для `.analytics` кнопка «Пересчитать» перенесена в содержимое раздела. `CardButton` получает `model` и `.contextMenu`; выбранная карточка дополнительно обведена акцентом.

## Дерево и артефакты

`TreeLine` и `treeHeader` используют колонки 100/160/48 pt, `font(.body)/.callout`, `help` с полным текстом. В `ArtifactSidebarRow` шрифт названия 13 pt, счётчика 12 pt, добавлен `.help(title)`.
