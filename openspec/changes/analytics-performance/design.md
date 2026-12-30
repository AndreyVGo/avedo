# Design: analytics-performance

`AnalyticsEngine.rowCount(report:facts:taskFields:calendar:now:)` берёт записи источника, строит карту полей и возвращает `filter(...).count`; сортировка и `AnalyticsRow` не выполняются. `AvedoModel.analyticsRowCount` вызывает его вместо `analyticsTable(...).totalRows`; ключ кеша прежний `(analyticsFactsVersion, report, day)`.

Дополнительного кеша таблиц не добавлено: профиль показал, что остаточные 0,30–0,35 с первого входа приходятся на построение фактов и таблицы выбранного отчёта, повторный вход — 0,11 с. Оптимизировать дальше имеет смысл только по отдельному замеру `analyticsFacts`/`analyticsTable` (например, порционная таблица), не усложняя существующие кеши.
