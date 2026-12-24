# Design: task-responsible-contacts

`DeskModel+Derived.responsiblePeopleSlice()` возвращает `people` целиком; `responsiblePersonNames` — уникальные непустые имена в порядке справочника. Кэши по `peopleVersion` продолжают работать. UI карточки задачи (`TaskWindowView`) уже использует `model.responsiblePersonNames` и добавляет текущее значение `card.who`, поэтому изменений в вёрстке не потребовалось.
