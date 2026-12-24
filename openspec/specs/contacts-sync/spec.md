# contacts-sync Specification

## Purpose
TBD - created by archiving change contacts-empty-group-guard. Update Purpose after archive.

## Requirements

### Requirement: Защита от массового пересоздания контактов

Если группа `Avedo` пуста, маппинг содержит записи, а в Avedo есть люди, синхронизация SHALL завершаться ошибкой без создания, обновления или удаления контактов в Apple «Контактах» и без изменения людей Avedo.

#### Scenario: Пустая группа при непустом маппинге

- **WHEN** в Apple «Контактах» группа `Avedo` пуста, в `contacts-map.json` есть записи, а в Avedo есть люди
- **THEN** синхронизация не вызывает создание/обновление/удаление контактов, показывает ошибку с причиной и сохраняет людей и маппинг без изменений
