# Design

## Контекст

Avedo хранит справочник людей в `people.json`. Нативное приложение «Контакты» хранит контакты в адресной книге macOS. Связь должна повторять уже принятый в проекте образец нативных интеграций: чистый протокол в `DeskCore`, адаптер в `Desk`, подставное хранилище в тестах, локальный маппинг вне `data/`, автоматическая синхронизация по триггерам и компактный статус в разделе.

## Решение

### Слой DeskCore

- `Contacts.swift`:
  - `DeskContact` (`identifier`, `name`, `email`, `phone`) — контакт в объёме переноса.
  - `ContactsGroupSnapshot` (`groupIdentifier`, `groupName`, `contacts`) и `ContactsLoadResult` (`.loaded`, `.denied`, `.failed(String)`).
  - `ContactsMappingEntry` и `ContactsMapping` — версия 1, `groupIdentifier`, `groupName` (по умолчанию «Avedo»), записи по `personID` с `contactIdentifier`, `lastSyncedName`, `lastSyncedEmail`, `lastSyncedPhone`, `lastSyncedOrganization`, `lastSyncedAt`; чтение отсутствующего/битого/более нового файла даёт пустой маппинг, запись атомарная.
  - `ContactsSync.plan(people:mapping:group:now:newPersonID:) -> ContactsSyncPlan` — чистая функция трёхстороннего сравнения и операций: `.applyToPerson`, `.updateContact`, `.createContact`, `.removeContact`, `.createPerson`.
  - `ContactsSyncOutcome`, `ContactsStatus` (`.idle`, `.syncing`, `.synced(Date)`, `.denied`, `.failed(String)`).
  - `ContactsStoring` — протокол `@MainActor`: `accessState`, `requestAccess`, `loadGroup`, `create`, `update`, `remove`, `startObservingChanges`, `stopObservingChanges`. У методов доступа/наблюдения есть дефолты в extension, чтобы тестовые заглушки были короткими.
- `DeskModel+Contacts.swift`: `use(_:)`, `requestContactsAccessIfNeeded()`, `scheduleContactsSync(reason:)`, `notifyContactsStoreChanged()`, `notifyContactsAppBecameActive/ResignedActive()` (последний метод — `notifyContactsAppResignedActive`), `stopContactsAutoSync()`, `syncContacts()`, `loadContactsMapping()/saveContactsMapping(_:)`; конвейер `performContactsSync` → `runContactsSync` с токеном, подавлением локального триггера (`contactsSuppressAutoSync`), pending-очередью и записью маппинга только по успешным шагам.
- Правила планировщика:
  - имя и телефон сравниваются после обрезки пробелов; почта — после обрезки и приведения к нижнему регистру (без изменения регистра при записи);
  - поле: равно → ничего; изменилось только в Avedo → запись в контакт; только в контактах → применение к человеку; изменилось по-разному → конфликт, побеждает Avedo (запись в контакт, счётчик конфликтов); одинаково — без записи;
  - организация: сравнивается без учёта регистра; организация контакта находит или создаёт компанию в «Компаниях» (по умолчанию вид «Вендор») и ставит её `companyID` человеку; компания из Avedo пишется в `CNContact.organizationName`;
  - все люди с маппингом и без обновляют запись `lastSynced*` после применения; новые люди создают контакт; пропавший контакт пересоздаётся; удалённый человек удаляет запись маппинга и связанный контакт из «Контактов»; существующий контакт без маппинга создаёт человека `.other`.

### Слой Desk

- `ContactsStore.swift`: `CNContactStore`, проверка `authorizationStatus(for: .contacts)`, запрос `requestAccess(for: .contacts)`, последовательная фоновая очередь, чтение всех контактов адресной книги (`enumerateContacts`, без фильтра по группе), чтение ключей `identifier/givenName/familyName/middleName/organizationName/emailAddresses/phoneNumbers` (без `note`, требующего entitlement), создание/обновление контакта, удаление связанного контакта через `CNSaveRequest.delete`, наблюдение `Notification.Name.CNContactStoreDidChange`.
- `DeskApp`: `model.use(ContactsStore())`; наблюдатели активации окна дополнительно вызывают `notifyContactsAppBecameActive/ResignedActive`.
- `PeopleView`: `.onAppear { model.requestContactsAccessIfNeeded() }`; при ошибке в шапке — красная строка с точной причиной и кнопкой «Повторить», при успехе статус скрыт; идентификаторы `people-contacts-*`. Список, фильтр и карточка человека не меняются, локальные поля сохраняются.
- `DeskRender`: `PreviewContacts` (подставной `ContactsStoring`) и синхронизация перед снимком `people.png`, чтобы проверить отсутствие статуса при успешной синхронизации.

### Приватность и доступ

- Читаются все контакты адресной книги; изменяются только связанные с людьми Avedo. При удалении человека из Avedo связанный контакт удаляется из «Контактов».
- Маппинг лежит в `Application Support/Avedo/contacts-map.json`, не в `data/` и не в git; в файлы `people.json` новые поля не добавляются.
- Доступ спрашивается только при первом входе в «Контакты»; на старте и в других разделах — нет. При отказе — статус `.denied`, без повторного системного диалога.
- В `Info.plist` — `NSContactsUsageDescription`; песочница и entitlements не добавляются.

### Проверка

- Чистые тесты планировщика и маппинга — `ContactsTests` на фикстурах без живых «Контактов».
- Тесты модели — `FakeContacts` (статус доступа, requestAccess, load/create/update/remove, сигнал изменений, управляемые задержки и время); проверяют запрос доступа только при входе в «Контакты», отсутствие чтения в других разделах, дебаунс, конфликт, создание/удаление, идемпотентность и ошибки записи.
- Рендер `people.png` / `people-dark.png` — статус в шапке; живой смоук — владелец на своём Mac.
