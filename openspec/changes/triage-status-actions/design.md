# Design: triage-status-actions

## Поведение

`TriageRow` заменяет статическую иконку статуса на `Button` с `buttonStyle(.plain)` и `contentShape(Rectangle())`. Нажатие вызывает `model.move(card.id, to: card.column == .done ? .work : .done)`. Подсказка и accessibilityLabel говорят «Закрыть задачу» или «Вернуть в работу», идентификатор — `triage-status-<id>`.

В меню `⋯` и контекстном меню добавлено подменю «Статус» (`triage-status-menu-<id>`): все `WorkColumn.allCases`, текущая колонка отмечена галочкой; выбор вызывает `model.move(card.id, to:)`. Пометка `needsTriage` и очередь не меняются.

## Проверки

Сборка, тесты 1154, `openspec validate --all`; живая проверка нажатия кружка и смены статуса через меню.
