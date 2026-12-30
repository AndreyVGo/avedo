import Foundation

extension AvedoModel {
    // MARK: - Подключение хранилища

    /// Подключает хранилище «Контактов». Само по себе ничего не читает и доступ
    /// не запрашивает: автосинхронизация ждёт триггеров, а системный запрос
    /// доступа бывает только при входе в «Люди» или при ручном `syncContacts()`.
    public func use(_ contacts: any ContactsStoring) {
        if let existing = contactsStore, contactsDriver.isObserving {
            existing.stopObservingChanges()
            _ = contactsDriver.endObserving()
        }
        contactsDriver.resetForNewStore()
        contactsStore = contacts
        startContactsObservingIfNeeded()
        startContactsFallbackTimerIfNeeded()
    }

    public var contactsHasStore: Bool { contactsStore != nil }

    public var contactsMapFile: URL? {
        if let contactsMapFileURL { return contactsMapFileURL }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent(ContactsMapping.fileName)
    }

    public func loadContactsMapping() -> ContactsMapping {
        ContactsMapping.load(from: contactsMapFile)
    }

    public func saveContactsMapping(_ mapping: ContactsMapping) {
        mapping.save(to: contactsMapFile)
    }

    /// Человек связан с контактом адресной книги «Контакты».
    public func isPersonInContacts(_ personID: String) -> Bool {
        guard let entry = loadContactsMapping().entries[personID] else { return false }
        return !entry.contactIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Исправляет старую ошибку синхронизации: компании, созданные из поля
    /// «Организация» контактов, получали тип «Вендор». Один раз переводим такие
    /// компании (по списку организаций из contacts-map.json) в «Другое».
    public func migrateContactsVendorCompaniesIfNeeded() {
        let key = "avedo.migration.contactsVendorCompanies"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key), let url = contactsMapFile else { return }
        let mapping = ContactsMapping.load(from: url)
        let organizations = Set(
            mapping.entries.values
                .map { $0.lastSyncedOrganization.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        guard !organizations.isEmpty else {
            defaults.set(true, forKey: key)
            return
        }
        var changed = false
        var updated = companies
        for index in updated.indices where updated[index].kind == .vendor {
            let name = updated[index].name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if organizations.contains(name) {
                updated[index].kind = .other
                changed = true
            }
        }
        if changed {
            let wasUndoing = isUndoing
            isUndoing = true
            companies = updated
            persist()
            isUndoing = wasUndoing
        }
        defaults.set(true, forKey: key)
    }

    // MARK: - Триггеры автосинхронизации

    /// Вход в раздел «Люди»: при первом входе спрашивает доступ, после доступа
    /// запускает синхронизацию. Отказ даёт статус `.denied` и сообщение.
    public func requestContactsAccessIfNeeded() {
        guard contactsAutoSyncEnabled, let store = contactsStore else { return }
        guard !contactsDriver.accessRequesting else { return }
        switch store.accessState {
        case .granted:
            contactsDriver.clearAccessRefused()
            scheduleContactsSync(reason: .peopleSection)
        case .notDetermined:
            guard !contactsDriver.accessRefused else {
                showContactsDeniedState()
                return
            }
            _ = contactsDriver.beginAccessRequest()
            let requested = store
            requested.requestAccess { [weak self] granted in
                guard let self else { return }
                self.contactsDriver.endAccessRequest()
                guard self.contactsStore === requested else { return }
                if granted {
                    self.contactsDriver.clearAccessRefused()
                    self.scheduleContactsSync(reason: .peopleSection)
                } else {
                    self.showContactsDeniedState()
                }
            }
        case .denied:
            showContactsDeniedState()
        }
    }

    /// Планирует синхронизацию по триггеру с дебаунсом и троттлингом.
    public func scheduleContactsSync(reason: ContactsSyncReason) {
        contactsDriver.schedule(reason: reason)
    }

    /// Внешнее изменение в «Контактах» (`CNContactStoreDidChange`).
    public func notifyContactsStoreChanged() {
        contactsDriver.storeChanged(reason: .storeChanged)
    }

    /// Возврат в приложение / активация окна.
    public func notifyContactsAppBecameActive() {
        contactsDriver.appBecameActive(reason: .appActivated)
    }

    public func notifyContactsAppResignedActive() {
        contactsDriver.appResignedActive()
    }

    /// Останавливает автосинхронизацию: отменяет таймеры и отписывает наблюдение.
    public func stopContactsAutoSync() {
        contactsDriver.stop()
        if contactsDriver.isObserving, let store = contactsStore {
            store.stopObservingChanges()
            _ = contactsDriver.endObserving()
        }
    }

    // MARK: - Ручная синхронизация (fallback / retry)

    /// Явная двусторонняя синхронизация людей Avedo с адресной книгой
    /// «Контактов». Работает всегда, в том числе при выключенной
    /// автосинхронизации, и может запросить доступ (ручной retry).
    public func syncContacts() {
        guard !contactsSyncing else { return }
        contactsDriver.cancelForManualSync()
        performContactsSync(reason: .manual)
    }

    // MARK: - Внутренняя машина синхронизации

    private static let contactsDeniedNotice = "Нет доступа к «Контактам». Разрешите Avedo доступ в «Настройках» → «Конфиденциальность и безопасность» → «Контакты» и повторите синхронизацию."

    /// Собирает драйвер автосинхронизации для «Контактов».
    func makeContactsSyncDriver() -> IntegrationSyncDriver<ContactsSyncReason> {
        IntegrationSyncDriver(
            classify: { reason in
                switch reason {
                case .localChange: return .local
                case .storeChanged: return .storeChange
                case .peopleSection, .appActivated, .fallbackTimer: return .throttled
                case .manual: return .manual
                }
            },
            isStoreAvailable: { [weak self] in self?.contactsStore != nil },
            isAccessGranted: { [weak self] in self?.contactsStore?.accessState == .granted },
            isSyncing: { [weak self] in self?.contactsSyncing ?? false },
            isFailed: { [weak self] in
                guard let self else { return false }
                if case .failed = self.contactsStatus { return true }
                return false
            },
            perform: { [weak self] reason in
                self?.performContactsSync(reason: reason)
            }
        )
    }

    private func startContactsObservingIfNeeded() {
        guard let store = contactsStore else { return }
        guard contactsDriver.beginObserving() else { return }
        store.startObservingChanges { [weak self] in
            self?.notifyContactsStoreChanged()
        }
    }

    private func startContactsFallbackTimerIfNeeded() {
        contactsDriver.startFallbackTimer(reason: .fallbackTimer)
    }

    private func showContactsDeniedState() {
        contactsSyncing = false
        contactsDriver.markAccessRefused()
        contactsStatus = .denied
        contactsNotice = Self.contactsDeniedNotice
    }

    private func drainContactsPendingSync() {
        contactsDriver.drainPending()
    }

    private func performContactsSync(reason: ContactsSyncReason) {
        guard !contactsSyncing else {
            contactsDriver.enqueue(reason: reason)
            return
        }
        let mapURL = contactsMapFile
        let mapping = ContactsMapping.load(from: mapURL)
        guard let store = contactsStore else {
            let message = "Контакты не подключены."
            contactsStatus = .failed(message)
            contactsNotice = message
            contactsSyncing = false
            return
        }
        contactsDriver.recordSyncAttempt()
        contactsSyncing = true
        contactsStatus = .syncing
        contactsNotice = nil
        let token = contactsDriver.nextToken()
        store.loadContacts { [weak self] result in
            guard let self, self.contactsDriver.token == token else { return }
            switch result {
            case .denied:
                self.showContactsDeniedState()
                self.drainContactsPendingSync()
            case .failed(let message):
                self.contactsSyncing = false
                self.contactsStatus = .failed(message)
                self.contactsNotice = "Не удалось прочитать «Контакты»: \(message)"
                self.drainContactsPendingSync()
            case .loaded(let snapshot):
                self.contactsDriver.clearAccessRefused()
                self.runContactsSync(
                    store: store,
                    snapshot: snapshot,
                    initial: mapping,
                    mapURL: mapURL,
                    token: token
                )
            }
        }
    }

    private func runContactsSync(
        store: any ContactsStoring,
        snapshot: ContactsSnapshot,
        initial: ContactsMapping,
        mapURL: URL?,
        token: Int
    ) {
        if snapshot.contacts.isEmpty, !initial.entries.isEmpty, !people.isEmpty {
            contactsSyncing = false
            let message = "Адресная книга пуста — синхронизация остановлена, чтобы не создать дубли."
            contactsStatus = .failed(message)
            contactsNotice = message
            drainContactsPendingSync()
            return
        }
        let model = self
        let now = Date()
        let plan = ContactsSync.plan(
            people: people,
            companies: companies,
            mapping: initial,
            snapshot: snapshot,
            now: now,
            newPersonID: { [weak model] taken in
                guard let model else { return "person-\(UUID().uuidString.lowercased())" }
                return model.nextID(prefix: "person", taken: taken)
            }
        )

        var nextPeople = people
        var nextCompanies = companies
        var failedPersonIDs: Set<String> = []
        var createdIdentifiers: [String: String] = [:]
        var failures = 0
        var failureReasons: [String] = []
        var outcome = ContactsSyncOutcome()
        outcome.conflicts = plan.conflicts.count

        func ensureCompany(named rawName: String) -> String? {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            if let existing = nextCompanies.first(where: {
                $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                return existing.id
            }
            let id = model.nextID(prefix: "company", taken: Set(nextCompanies.map(\.id)))
            nextCompanies.append(Company(id: id, name: name, kind: .other))
            outcome.createdCompanies += 1
            return id
        }

        func persistPeople() {
            guard nextPeople != model.people || nextCompanies != model.companies else { return }
            let wasUndoing = model.isUndoing
            model.isUndoing = true
            model.contactsDriver.beginSuppressing()
            model.people = nextPeople
            model.companies = nextCompanies
            model.persist()
            model.contactsDriver.endSuppressing()
            model.isUndoing = wasUndoing
        }

        func finish() {
            guard model.contactsDriver.token == token else { return }
            persistPeople()

            var mapping = initial
            mapping.version = ContactsMapping.currentVersion
            for (personID, var entry) in plan.entries where !failedPersonIDs.contains(personID) {
                if entry.contactIdentifier.isEmpty {
                    guard let identifier = createdIdentifiers[personID], !identifier.isEmpty else { continue }
                    entry.contactIdentifier = identifier
                }
                mapping.entries[personID] = entry
            }
            for personID in plan.dropPersonIDs where !failedPersonIDs.contains(personID) {
                mapping.entries.removeValue(forKey: personID)
            }
            let nextMapping = mapping.normalized()
            if nextMapping != initial {
                nextMapping.save(to: mapURL)
            }

            outcome.failures = failures
            model.contactsOutcome = outcome
            let summary = outcome.summary
            if failures > 0 {
                let reasons = failureReasons.prefix(3).joined(separator: "; ")
                let tail = reasons.isEmpty
                    ? " Часть изменений не записалась — повторите синхронизацию."
                    : " Причина: \(reasons)"
                let message = summary + tail
                model.contactsStatus = .failed(message)
                model.contactsNotice = message
            } else {
                model.contactsStatus = .synced(Date())
                model.contactsNotice = summary
            }
            model.contactsSyncing = false
            model.drainContactsPendingSync()
        }

        func run(_ index: Int) {
            guard index < plan.actions.count else {
                finish()
                return
            }
            switch plan.actions[index] {
            case .applyToPerson(let change):
                if let position = nextPeople.firstIndex(where: { $0.id == change.personID }) {
                    if let name = change.name {
                        nextPeople[position].name = name
                    }
                    if let email = change.email {
                        nextPeople[position].email = email.isEmpty ? nil : email
                    }
                    if let phone = change.phone {
                        nextPeople[position].phone = phone.isEmpty ? nil : phone
                    }
                    if let organization = change.organization {
                        nextPeople[position].companyID = ensureCompany(named: organization)
                    }
                    outcome.updatedPeople += 1
                }
                run(index + 1)
            case .createPerson(let created):
                var person = created.person
                person.companyID = ensureCompany(named: created.organization)
                nextPeople.append(person)
                outcome.createdPeople += 1
                run(index + 1)
            case .updateContact(let personID, let contact):
                store.update(contact) { ok, reason in
                    if ok {
                        outcome.updatedContacts += 1
                    } else {
                        failedPersonIDs.insert(personID)
                        failures += 1
                        failureReasons.append("обновление контакта: \(reason ?? "неизвестная ошибка")")
                    }
                    run(index + 1)
                }
            case .createContact(let personID, let contact, let isRecreate):
                store.create(contact) { created, reason in
                    if let created, !created.identifier.isEmpty {
                        createdIdentifiers[personID] = created.identifier
                        if isRecreate {
                            outcome.recreatedContacts += 1
                        } else {
                            outcome.createdContacts += 1
                        }
                    } else {
                        failedPersonIDs.insert(personID)
                        failures += 1
                        failureReasons.append("создание контакта: \(reason ?? "неизвестная ошибка")")
                    }
                    run(index + 1)
                }
            case .removeContact(let personID, let identifier):
                store.remove(identifier: identifier) { ok, reason in
                    if ok {
                        outcome.removedContacts += 1
                    } else {
                        failedPersonIDs.insert(personID)
                        failures += 1
                        failureReasons.append("удаление контакта: \(reason ?? "неизвестная ошибка")")
                    }
                    run(index + 1)
                }
            }
        }

        run(0)
    }
}
