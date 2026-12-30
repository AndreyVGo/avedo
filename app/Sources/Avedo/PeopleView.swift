import AvedoCore
import SwiftUI

struct PeopleView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var filter: PersonKind?
    @AvedoState private var editor: PersonEditor?
    @AvedoState private var customerPage: Person?
    @AvedoState private var query = ""
    @AvedoState private var visibleLimit = AvedoPaging.listPageSize
    @AvedoState private var showsTypeFilter = false

    private enum Columns {
        static let kind: CGFloat = 96
        static let company: CGFloat = 168
        static let contacts: CGFloat = 208
        static let tasks: CGFloat = 56
        static let menu: CGFloat = 26
    }

    var body: some View {
        let page = model.personPage(query: query, kind: filter, offset: 0, limit: visibleLimit)
        let names = model.companyNamesMap()
        let counts = model.personCardCounts()
        return DirectoryScaffold(
            items: page.items,
            hasMore: page.hasMore,
            onLoadMore: { visibleLimit += AvedoPaging.listPageSize },
            controls: { controls },
            header: { headerRow },
            row: { person in
                row(person, companyNames: names, cardCounts: counts)
            },
            empty: { emptyState }
        )
        .onChange(of: filter) { _ in
            visibleLimit = AvedoPaging.listPageSize
        }
        .onChange(of: query) { _ in
            visibleLimit = AvedoPaging.listPageSize
        }
        .sheet(item: $editor) { draft in
            PersonForm(model: model, person: draft.person)
        }
        .sheet(item: $customerPage) { person in
            CustomerPage(model: model, person: person)
        }
        .onAppear {
            consumeOpenTarget()
            model.requestContactsAccessIfNeeded()
        }
        .onChange(of: model.openPersonID) { _ in consumeOpenTarget() }
    }

    private func consumeOpenTarget() {
        guard let id = model.takeOpenPersonID(),
              let person = model.people.first(where: { $0.id == id }) else { return }
        customerPage = person
    }

    private var controls: some View {
        HStack(spacing: 10) {
            DirectorySearchField(
                text: $query,
                prompt: "Поиск имени, компании, почты",
                identifier: "people-search",
                accessibilityLabel: "Поиск контактов"
            )
            typeFilterButton
            Spacer(minLength: 8)
            contactsStatusView
            Button {
                editor = PersonEditor(person: nil)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 20, height: 16)
            }
            .buttonStyle(.borderedProminent)
            .help("Добавить человека")
            .accessibilityLabel("Добавить человека")
            .accessibilityIdentifier("person-add")
        }
    }

    private var typeFilterButton: some View {
        Button {
            showsTypeFilter.toggle()
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: filter?.pluralTitle ?? deskLocalized("Все типы"))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Тип человека")
        .accessibilityIdentifier("people-filter")
        .popover(isPresented: $showsTypeFilter, arrowEdge: .bottom) {
            typeFilterPopover
        }
    }

    private var typeFilterPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            filterOption(
                title: deskLocalized("Все типы"),
                count: model.people.count,
                selected: filter == nil,
                identifier: "people-filter-all"
            ) {
                filter = nil
            }
            Divider()
                .padding(.vertical, 4)
            ForEach(PersonKind.allCases) { kind in
                filterOption(
                    title: kind.pluralTitle,
                    count: model.people.filter { $0.kind == kind }.count,
                    selected: filter == kind,
                    identifier: "people-filter-\(kind.rawValue)"
                ) {
                    filter = kind
                }
            }
        }
        .padding(6)
        .frame(minWidth: 210)
    }

    private func filterOption(
        title: String,
        count: Int,
        selected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            showsTypeFilter = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 14)
                Text(verbatim: title)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(verbatim: "\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(selected ? "selected" : "")
    }

    private var contactsNoticeIsError: Bool {
        switch model.contactsStatus {
        case .denied, .failed: true
        default: false
        }
    }

    private var contactsStatusText: String {
        switch model.contactsStatus {
        case .idle:
            return deskLocalized("Контакты: не синхронизировано")
        case .syncing:
            return deskLocalized("Контакты: синхронизация…")
        case .synced:
            return deskLocalized("Контакты: синхронизировано")
        case .denied:
            return deskLocalized("Контакты: нет доступа")
        case .failed:
            return deskLocalized("Контакты: ошибка синхронизации")
        }
    }

    private var contactsDetail: String? {
        if let notice = model.contactsNotice, !notice.isEmpty { return notice }
        return nil
    }

    @ViewBuilder
    private var contactsStatusView: some View {
        if model.contactsHasStore {
            if contactsNoticeIsError {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                    Text(contactsStatusText)
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .lineLimit(1)
                        .help(contactsDetail ?? "")
                        .accessibilityIdentifier("people-contacts-status")
                    Button("Повторить") {
                        model.syncContacts()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(model.contactsSyncing)
                    .help("Повторить синхронизацию с «Контактами»")
                    .accessibilityIdentifier("people-contacts-retry")
                    Menu {
                        Button("Синхронизировать сейчас") {
                            model.syncContacts()
                        }
                        .disabled(model.contactsSyncing)
                        .accessibilityIdentifier("people-contacts-sync-now")
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(width: 18, height: 18)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Действия синхронизации с «Контактами»")
                    .accessibilityLabel("Синхронизация с Контактами")
                    .accessibilityIdentifier("people-contacts-menu")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("people-contacts-header")
            } else if model.contactsSyncing || model.contactsStatus == .syncing {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Синхронизация…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("people-contacts-status")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("people-contacts-header")
            } else if case .synced(let date) = model.contactsStatus {
                Button {
                    model.syncContacts()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Синхронизировано")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("people-contacts-status")
                        Text(verbatim: date.formatted(date: .omitted, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    }
                }
                .buttonStyle(.plain)
                .help("Синхронизировать с «Контактами»")
                .accessibilityLabel("Синхронизировать с «Контактами»")
                .accessibilityIdentifier("people-contacts-sync")
            } else {
                Button {
                    model.syncContacts()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(contactsStatusText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("people-contacts-status")
                    }
                }
                .buttonStyle(.plain)
                .help("Синхронизировать с «Контактами»")
                .accessibilityLabel("Синхронизировать с «Контактами»")
                .accessibilityIdentifier("people-contacts-sync")
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Имя")
            DirectoryHeaderCell("Тип", width: Columns.kind)
            DirectoryHeaderCell("Компания", width: Columns.company)
            DirectoryHeaderCell("Контакты", width: Columns.contacts)
            DirectoryHeaderCell("Задачи", width: Columns.tasks, alignment: .trailing)
            DirectoryHeaderCell("", width: Columns.menu, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AvedoPlaceholder(
                title: "Ничего не найдено",
                systemImage: "magnifyingglass",
                actionTitle: "Очистить поиск",
                action: { query = "" }
            )
        } else if filter != nil {
            AvedoPlaceholder(
                title: "Здесь пусто",
                systemImage: "person.2",
                actionTitle: "Показать все контакты",
                action: { filter = nil }
            )
        } else {
            AvedoPlaceholder(title: "Контактов пока нет", systemImage: "person.2")
        }
    }

    private func row(_ person: Person, companyNames: [String: String], cardCounts: [String: Int]) -> some View {
        let companyName = person.companyID.flatMap { companyNames[$0] }
        let taskCount = cardCounts[person.id] ?? 0
        return HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                AvedoAvatar(imageName: person.avatar, name: person.name, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                        .lineLimit(1)
                    if let note = person.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DirectoryTag(title: person.kind.title)
                .frame(width: Columns.kind, alignment: .leading)
            Text(verbatim: companyName ?? "—")
                .font(.callout)
                .foregroundStyle(companyName == nil
                    ? Color(nsColor: .tertiaryLabelColor)
                    : Color(nsColor: .secondaryLabelColor))
                .lineLimit(1)
                .frame(width: Columns.company, alignment: .leading)
                .help(companyName ?? "")
            VStack(alignment: .leading, spacing: 2) {
                if let email = person.email {
                    Text(email)
                        .font(.callout)
                        .lineLimit(1)
                }
                if let phone = person.phone {
                    Text(phone)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if person.email == nil && person.phone == nil {
                    Text("—")
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Columns.contacts, alignment: .leading)
            DirectoryCountText(count: taskCount, dashWhenZero: true)
                .frame(width: Columns.tasks, alignment: .trailing)
                .help(taskCount == 0 ? deskLocalized("Задач нет") : Plural.tasks(taskCount))
            EllipsisMenu(label: "Действия с \(person.name)", identifier: "person-menu-\(person.id)") {
                if person.kind == .customer {
                    Button("Страница заказчика") {
                        customerPage = person
                    }
                    Divider()
                }
                Button("Изменить") {
                    editor = PersonEditor(person: person)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deletePerson(person.id)
                }
            }
            .frame(width: Columns.menu, alignment: .center)
        }
        .font(.callout)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { customerPage = person }
        .help("Открыть карточку человека")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("person-\(person.id)")
    }
}

private struct CustomerPage: View {
    @ObservedObject var model: AvedoModel
    var person: Person
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var name: String
    @AvedoState private var kind: PersonKind
    @AvedoState private var email: String
    @AvedoState private var phone: String
    @AvedoState private var note: String
    @AvedoState private var companyID: String
    @AvedoState private var avatarName: String?
    @AvedoState private var inContacts = false
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, person: Person) {
        self.model = model
        self.person = person
        _name = AvedoState(initialValue: person.name)
        _kind = AvedoState(initialValue: person.kind)
        _email = AvedoState(initialValue: person.email ?? "")
        _phone = AvedoState(initialValue: person.phone ?? "")
        _note = AvedoState(initialValue: person.note ?? "")
        _companyID = AvedoState(initialValue: person.companyID ?? "")
        _avatarName = AvedoState(initialValue: person.avatar)
    }

    private var emailError: String? {
        AvedoValidation.emailError(email)
    }

    private var phoneError: String? {
        AvedoValidation.phoneError(phone)
    }

    private var validationReason: String? {
        if let emailError { return emailError }
        if let phoneError { return phoneError }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deskLocalized("Впишите имя")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note, companyID]
    }

    private var storedDraftKey: [String]? {
        guard let stored = model.people.first(where: { $0.id == person.id }) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
            stored.companyID ?? "",
        ]
    }

    private var needsSave: Bool {
        canSave && storedDraftKey != draftKey
    }

    var body: some View {
        let current = model.people.first(where: { $0.id == person.id }) ?? person
        let cards = model.cards(ofCustomer: current.name)
        let company = companyID.isEmpty ? nil : model.company(companyID)
        let contracts = company.map { model.contracts(ofCompany: $0.id) } ?? []
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                AvedoAvatar(imageName: avatarName, name: name, size: 44)
                DirectoryTitleField(
                    text: $name,
                    placeholder: "Имя",
                    identifier: "person-page-title"
                )
                AvedoAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "person-page",
                    onUndo: { undo() }
                )
                DirectoryTag(title: kind.title)
                Button(avatarName == nil ? "Фото…" : "Заменить фото…") {
                    uploadAvatar()
                }
                .buttonStyle(.bordered)
                .help("Загрузить локальное изображение для человека")
                if avatarName != nil {
                    Button("Убрать") {
                        avatarName = nil
                        model.setPersonAvatar(person.id, avatar: nil)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("person-page-close")
            }
            Form {
                Section("Человек") {
                    PersonFieldsForm.content(
                        model: model,
                        name: $name,
                        kind: $kind,
                        email: $email,
                        phone: $phone,
                        note: $note,
                        companyID: $companyID,
                        prefix: "person-page",
                        companyPlaceholder: "Не указана",
                        companyBeforeContacts: true,
                        noteLines: 2 ... 4,
                        emailError: emailError,
                        phoneError: phoneError
                    )
                    Label {
                        Text(LocalizedStringKey(inContacts ? "В Контактах" : "Нет в Контактах"))
                    } icon: {
                        Image(systemName: inContacts ? "checkmark.circle" : "circle")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("person-page-contacts")
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 280)
            if kind == .customer || company != nil {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    if kind == .customer {
                        tasksPanel(cards)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    if let company {
                        companyProjectsPanel(company, contracts: contracts)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 760, minHeight: 600, alignment: .topLeading)
        .accessibilityIdentifier("customer-page-\(person.id)")
        .onAppear {
            inContacts = model.isPersonInContacts(person.id)
        }
        .onChange(of: model.contactsStatus) { _ in
            inContacts = model.isPersonInContacts(person.id)
        }
        .onChange(of: draftKey) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func tasksPanel(_ cards: [WorkCard]) -> some View {
        PanelBox(title: "Задачи", count: cards.isEmpty ? nil : cards.count) {
            VStack(alignment: .leading, spacing: 6) {
                if cards.isEmpty {
                    Text("Заказчик не указан ни в одной задаче.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(cards) { card in
                        Button {
                            dismiss()
                            model.open(card.id)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "checkmark.square")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16, height: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.title)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                    Text(card.column.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                            }
                            .padding(.vertical, 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("customer-card-\(card.id)")
                    }
                }
            }
        }
    }

    private func companyProjectsPanel(_ company: Company, contracts: [ContractNode]) -> some View {
        PanelBox(title: "Проекты компании", count: contracts.isEmpty ? nil : contracts.count) {
            VStack(alignment: .leading, spacing: 6) {
                if contracts.isEmpty {
                    Text("Проектов с этой компанией пока нет.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(contracts) { node in
                        let counts = model.contractChildCounts(node.id)
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.title)
                                    .lineLimit(1)
                                Text("доп. соглашений: \(counts.amendments) · эпиков: \(counts.epics)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .accessibilityIdentifier("person-company-projects")
    }

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func saveNow() -> AvedoAutosaveOutcome {
        guard validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        model.updatePerson(
            person.id,
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        guard let after = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.people.first(where: { $0.id == person.id })) { saved in
                model.updatePerson(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note,
                    companyID: saved.companyID
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ person: Person) {
        name = person.name
        kind = person.kind
        email = person.email ?? ""
        phone = person.phone ?? ""
        note = person.note ?? ""
        companyID = person.companyID ?? ""
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        autosave.flush(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func close() {
        if flush() { dismiss() }
    }

    private func uploadAvatar() {
        guard let image = AvatarStore.chooseImage(),
              let filename = AvatarStore.save(image, prefix: "person", id: person.id) else { return }
        avatarName = filename
        model.setPersonAvatar(person.id, avatar: filename)
    }
}
private struct PersonEditor: Identifiable {
    let id = UUID()
    let person: Person?
}

private struct PersonForm: View {
    @ObservedObject var model: AvedoModel
    let person: Person?
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var name: String
    @AvedoState private var kind: PersonKind
    @AvedoState private var email: String
    @AvedoState private var phone: String
    @AvedoState private var note: String
    @AvedoState private var companyID: String
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, person: Person?) {
        self.model = model
        self.person = person
        _name = AvedoState(initialValue: person?.name ?? "")
        _kind = AvedoState(initialValue: person?.kind ?? .other)
        _email = AvedoState(initialValue: person?.email ?? "")
        _phone = AvedoState(initialValue: person?.phone ?? "")
        _note = AvedoState(initialValue: person?.note ?? "")
        _companyID = AvedoState(initialValue: person?.companyID ?? "")
    }

    private var emailError: String? {
        AvedoValidation.emailError(email)
    }

    private var phoneError: String? {
        AvedoValidation.phoneError(phone)
    }

    private var validationReason: String? {
        if let emailError { return emailError }
        if let phoneError { return phoneError }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deskLocalized("Впишите имя")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note, companyID]
    }

    private var storedDraftKey: [String]? {
        guard let id = person?.id,
              let stored = model.people.first(where: { $0.id == id }) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
            stored.companyID ?? "",
        ]
    }

    private var needsSave: Bool {
        person != nil && canSave && storedDraftKey != draftKey
    }

    var body: some View {
        Form {
            Section("Человек") {
                PersonFieldsForm.content(
                    model: model,
                    name: $name,
                    kind: $kind,
                    email: $email,
                    phone: $phone,
                    note: $note,
                    companyID: $companyID,
                    prefix: "person-form",
                    companyPlaceholder: "Без компании",
                    companyBeforeContacts: false,
                    noteLines: 3 ... 6,
                    emailError: emailError,
                    phoneError: phoneError
                )
            }
            HStack {
                if person == nil {
                    Button("Отмена", role: .cancel) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Добавить") {
                        add()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
                    .help(canSave ? "Добавить человека" : (emailError ?? phoneError ?? "Впишите имя"))
                    .accessibilityIdentifier("person-form-add")
                } else {
                    Spacer()
                    AvedoAutosaveFeedback(
                        state: autosave.state,
                        canUndo: autosave.canUndo,
                        identifier: "person-form",
                        onUndo: { undo() }
                    )
                    Button("Закрыть") {
                        close()
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("person-form-close")
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
        .onChange(of: draftKey) { _ in
            guard person != nil else { return }
            schedule()
        }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func add() {
        guard canSave else { return }
        model.addPerson(
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        dismiss()
    }

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveExisting() }
        )
    }

    private func saveExisting() -> AvedoAutosaveOutcome {
        guard let person, validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        model.updatePerson(
            person.id,
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        guard let after = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.people.first(where: { $0.id == person.id })) { saved in
                model.updatePerson(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note,
                    companyID: saved.companyID
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ person: Person) {
        name = person.name
        kind = person.kind
        email = person.email ?? ""
        phone = person.phone ?? ""
        note = person.note ?? ""
        companyID = person.companyID ?? ""
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        guard person != nil else { return true }
        return autosave.flush(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveExisting() }
        )
    }

    private func close() {
        if flush() { dismiss() }
    }
}
