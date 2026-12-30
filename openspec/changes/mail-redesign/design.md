# Design: mail-redesign

## Раскладка

`MailView` для `.connected` рисует `VStack`: возможная плашка ошибки/заметка, затем `HStack` из `mailboxList`, `letterList` и `detail` в рамке `textBackgroundColor` со скруглением 11 pt. Горизонтальные отступы — `AvedoSpacing.page`; внутренние панели разделены `Divider`.

## Папки

`mailboxList` шириной 162 pt с подложкой `primary.opacity(0.035)`. Сверху `folderToolbar` (обновить, новое письмо, отметить все прочитанными) с прежними `mail-refresh`, `mail-new`, `mail-mark-all-read`. Ниже — «Непрочитанные», избранное, аккаунты с вложенными папками; аккаунты и папки сохраняют drag-and-drop, контекстные меню и `mail-box-*`/`mail-account-*`.

## Список

`letterList` — `VStack(spacing: 0)` с `mailListHeader` (поиск на всю ширину, ниже `filterMenu` и `mailMoreMenu`), затем список. Ширина 250–312 pt. `letterSummary` — отправитель + дата, тема + иконки, сниппет. Фильтр содержит только фильтры, периоды и сортировку с галочками; индекс и «искать во всех ящиках» — в `mailMoreMenu`. Сохранены `mail-search`, `mail-search-scope`, `mail-filter`, `mail-selection-bar` и клавиатурная навигация.

## Читалка

`readerHeader` — тема 17 pt bold, аватар с инициалами, отправитель и дата, действия `reply`/`reply-all`/`forward`/меню, строка связанных задач и «К задачам». Тело письма и вложения — в прокрутке под разделителем. Пустое состояние — иконка и «Выберите письмо» по центру. Форма черновика сохранена без изменений логики.

## Проверки

- `swift build`, `swift test` (1151 тест), `openspec validate --all`.
- Живой рендер: заголовок «128 непрочитанных», три панели, плотный список, читалка и пустое состояние.
