# Design: contacts-company-kind

`CompanyKind` получает case `other` (rawValue `other`, title «Другое» / «Other»). `DeskModel+Contacts.ensureCompany` создаёт новые компании с `.other`. `CompanySearchPicker.defaultKind` и `newKind` по умолчанию `.other`; `ContractsView` продолжает передавать `.customer` для нового заказчика.

Миграция `migrateContactsVendorCompaniesIfNeeded()` читает `contacts-map.json`, собирает `lastSyncedOrganization`, переводит совпадающие по имени компании из `.vendor` в `.other` и сохраняет снимок; выполняется один раз в `DeskApp.makeModel()` вне `--render-dir`. Старые `companies.json` без поля читаются как раньше.
