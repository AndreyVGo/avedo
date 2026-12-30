import AvedoCore
import SwiftUI

struct CompaniesView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var filter: CompanyKind?
    @AvedoState private var editor: CompanyEditor?
    @AvedoState private var page: Company?
    @AvedoState private var query = ""
    @AvedoState private var visibleLimit = AvedoPaging.listPageSize

    private enum Columns {
        static let kind: CGFloat = 104
        static let contacts: CGFloat = 208
        static let people: CGFloat = 56
        static let projects: CGFloat = 64
        static let menu: CGFloat = 24
    }

    var body: some View {
        let page = model.companyPage(query: query, kind: filter, offset: 0, limit: visibleLimit)
        let counts = model.companyCounts()
        return DirectoryScaffold(
            items: page.items,
            hasMore: page.hasMore,
            onLoadMore: { visibleLimit += AvedoPaging.listPageSize },
            controls: { controls },
            header: { headerRow },
            row: { company in
                row(
                    company,
                    peopleCount: counts.people[company.id] ?? 0,
                    contractCount: counts.contracts[company.id] ?? 0
                )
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
            CompanyForm(model: model, company: draft.company)
        }
        .sheet(item: $page) { company in
            CompanyPage(model: model, company: company)
        }
        .onAppear { consumeOpenTarget() }
        .onChange(of: model.openCompanyID) { _ in consumeOpenTarget() }
    }

    private func consumeOpenTarget() {
        guard let id = model.takeOpenCompanyID(),
              let company = model.company(id) else { return }
        page = company
    }

    private var searchField: some View {
        DirectorySearchField(
            text: $query,
            prompt: "Поиск компании, контакта, проекта",
            identifier: "companies-search",
            accessibilityLabel: "Поиск компаний"
        )
    }

    private var kindFilter: some View {
        Picker("Тип", selection: $filter) {
            Text(verbatim: "\(deskLocalized("Все")) \(model.companies.count)")
                .tag(CompanyKind?.none)
            ForEach(CompanyKind.allCases) { kind in
                Text(verbatim: "\(kind.pluralTitle) \(kindCount(kind))")
                    .tag(Optional(kind))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 460)
        .accessibilityLabel("Тип компании")
        .accessibilityIdentifier("companies-filter")
    }

    private var addButton: some View {
        Button("+ Компания") {
            editor = CompanyEditor(company: nil)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("company-add")
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                searchField
                kindFilter
                Spacer(minLength: 8)
                addButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    searchField
                    Spacer(minLength: 8)
                    addButton
                }
                kindFilter
            }
        }
    }

    private func kindCount(_ kind: CompanyKind) -> Int {
        model.companies.filter { $0.kind == kind }.count
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Компания")
            DirectoryHeaderCell("Тип", width: Columns.kind)
            DirectoryHeaderCell("Контакты", width: Columns.contacts)
            DirectoryHeaderCell("Люди", width: Columns.people, alignment: .trailing)
            DirectoryHeaderCell("Проекты", width: Columns.projects, alignment: .trailing)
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
                systemImage: "building.2",
                actionTitle: "Показать все компании",
                action: { filter = nil }
            )
        } else {
            AvedoPlaceholder(title: "Компаний пока нет", systemImage: "building.2")
        }
    }

    private func row(_ company: Company, peopleCount: Int, contractCount: Int) -> some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                AvedoAvatar(imageName: company.avatar, name: company.name, isCompany: true, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(company.name)
                        .lineLimit(1)
                    if let note = company.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DirectoryTag(title: company.kind.title)
                .frame(width: Columns.kind, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let email = company.email {
                    Text(email)
                        .font(.callout)
                        .lineLimit(1)
                }
                if let phone = company.phone {
                    Text(phone)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if company.email == nil && company.phone == nil {
                    Text("—")
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Columns.contacts, alignment: .leading)
            DirectoryCountText(count: peopleCount)
                .frame(width: Columns.people, alignment: .trailing)
            DirectoryCountText(count: contractCount)
                .frame(width: Columns.projects, alignment: .trailing)
                .help(projectsHelp(company))
            EllipsisMenu(label: "Действия с \(company.name)", identifier: "company-menu-\(company.id)") {
                Button("Карточка компании") {
                    page = company
                }
                Button("Изменить") {
                    editor = CompanyEditor(company: company)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteCompany(company.id)
                }
            }
            .frame(width: Columns.menu, alignment: .center)
        }
        .font(.callout)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { page = company }
        .help("Открыть карточку компании")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("company-\(company.id)")
    }

    private func projectsHelp(_ company: Company) -> String {
        let titles = model.contracts(ofCompany: company.id).map(\.title)
        return titles.isEmpty ? deskLocalized("Проектов нет") : titles.joined(separator: ", ")
    }
}

private struct CompanyEditor: Identifiable {
    let id = UUID()
    let company: Company?
}

private struct CompanyForm: View {
    @ObservedObject var model: AvedoModel
    let company: Company?
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var name: String
    @AvedoState private var kind: CompanyKind
    @AvedoState private var email: String
    @AvedoState private var phone: String
    @AvedoState private var note: String
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, company: Company?) {
        self.model = model
        self.company = company
        _name = AvedoState(initialValue: company?.name ?? "")
        _kind = AvedoState(initialValue: company?.kind ?? .customer)
        _email = AvedoState(initialValue: company?.email ?? "")
        _phone = AvedoState(initialValue: company?.phone ?? "")
        _note = AvedoState(initialValue: company?.note ?? "")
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
            return deskLocalized("Впишите название компании")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note]
    }

    private var storedDraftKey: [String]? {
        guard let id = company?.id, let stored = model.company(id) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
        ]
    }

    private var needsSave: Bool {
        company != nil && canSave && storedDraftKey != draftKey
    }

    var body: some View {
        Form {
            Section("Компания") {
                CompanyFieldsForm.content(
                    name: $name,
                    kind: $kind,
                    email: $email,
                    phone: $phone,
                    note: $note,
                    prefix: "company-form",
                    noteLines: 3 ... 6,
                    emailError: emailError,
                    phoneError: phoneError
                )
            }
            HStack {
                if company == nil {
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
                    .help(canSave ? "Добавить компанию" : (emailError ?? phoneError ?? "Впишите название компании"))
                    .accessibilityIdentifier("company-form-add")
                } else {
                    Spacer()
                    AvedoAutosaveFeedback(
                        state: autosave.state,
                        canUndo: autosave.canUndo,
                        identifier: "company-form",
                        onUndo: { undo() }
                    )
                    Button("Закрыть") {
                        close()
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("company-form-close")
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
        .onChange(of: draftKey) { _ in
            guard company != nil else { return }
            schedule()
        }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func add() {
        guard canSave else { return }
        model.addCompany(name: name, kind: kind, email: email, phone: phone, note: note)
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
        guard let company, validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.company(company.id) else { return .saved() }
        model.updateCompany(company.id, name: name, kind: kind, email: email, phone: phone, note: note)
        guard let after = model.company(company.id) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.company(company.id)) { saved in
                model.updateCompany(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ company: Company) {
        name = company.name
        kind = company.kind
        email = company.email ?? ""
        phone = company.phone ?? ""
        note = company.note ?? ""
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        guard company != nil else { return true }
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

private struct CompanyPage: View {
    @ObservedObject var model: AvedoModel
    var company: Company
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var name: String
    @AvedoState private var kind: CompanyKind
    @AvedoState private var email: String
    @AvedoState private var phone: String
    @AvedoState private var note: String
    @AvedoState private var avatarName: String?
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, company: Company) {
        self.model = model
        self.company = company
        _name = AvedoState(initialValue: company.name)
        _kind = AvedoState(initialValue: company.kind)
        _email = AvedoState(initialValue: company.email ?? "")
        _phone = AvedoState(initialValue: company.phone ?? "")
        _note = AvedoState(initialValue: company.note ?? "")
        _avatarName = AvedoState(initialValue: company.avatar)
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
            return deskLocalized("Впишите название компании")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note]
    }

    private var storedDraftKey: [String]? {
        guard let stored = model.company(company.id) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
        ]
    }

    private var needsSave: Bool {
        canSave && storedDraftKey != draftKey
    }

    var body: some View {
        let people = model.people(ofCompany: company.id)
        let contracts = model.contracts(ofCompany: company.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                AvedoAvatar(imageName: avatarName, name: name, isCompany: true, size: 44)
                DirectoryTitleField(
                    text: $name,
                    placeholder: "Название компании",
                    identifier: "company-page-title"
                )
                AvedoAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "company-page",
                    onUndo: { undo() }
                )
                DirectoryTag(title: kind.title)
                Button(avatarName == nil ? "Логотип…" : "Заменить логотип…") {
                    uploadAvatar()
                }
                .buttonStyle(.bordered)
                .help("Загрузить локальное изображение для компании")
                if avatarName != nil {
                    Button("Убрать") {
                        avatarName = nil
                        model.setCompanyAvatar(company.id, avatar: nil)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("company-page-close")
            }
            Form {
                Section("Компания") {
                    CompanyFieldsForm.content(
                        name: $name,
                        kind: $kind,
                        email: $email,
                        phone: $phone,
                        note: $note,
                        prefix: "company-page",
                        noteLines: 2 ... 4,
                        emailError: emailError,
                        phoneError: phoneError
                    )
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 240)
            Divider()
            HStack(alignment: .top, spacing: 12) {
                PanelBox(title: "Люди компании", count: people.count) {
                    if people.isEmpty {
                        Text("Людей компании пока нет.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(people) { person in
                        HStack(spacing: 8) {
                            AvedoAvatar(imageName: person.avatar, name: person.name, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name)
                                    .lineLimit(1)
                                let details = [
                                    person.kind.title,
                                    person.email ?? "",
                                    person.phone ?? "",
                                ].filter { !$0.isEmpty }
                                Text(details.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                PanelBox(title: "Проекты", count: contracts.count) {
                    if contracts.isEmpty {
                        Text("Проектов с этой компанией пока нет.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(contracts) { node in
                        let counts = model.contractChildCounts(node.id)
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.title)
                                Text("доп. соглашений: \(counts.amendments) · эпиков: \(counts.epics)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .frame(minWidth: 760, minHeight: 600, alignment: .topLeading)
        .accessibilityIdentifier("company-page-\(company.id)")
        .onChange(of: draftKey) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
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
        guard let previous = model.company(company.id) else { return .saved() }
        model.updateCompany(company.id, name: name, kind: kind, email: email, phone: phone, note: note)
        guard let after = model.company(company.id) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.company(company.id)) { saved in
                model.updateCompany(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ company: Company) {
        name = company.name
        kind = company.kind
        email = company.email ?? ""
        phone = company.phone ?? ""
        note = company.note ?? ""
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
              let filename = AvatarStore.save(image, prefix: "company", id: company.id) else { return }
        avatarName = filename
        model.setCompanyAvatar(company.id, avatar: filename)
    }
}
