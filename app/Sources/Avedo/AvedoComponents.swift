import AvedoCore
import SwiftUI

// MARK: - Панели и карточки

struct PanelBox<Content: View>: View {
    var title: String
    var count: Int?
    var note: String?
    let content: Content

    init(title: String, count: Int? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LocalizedStringKey(title))
                    .font(.headline)
                if let count {
                    Text("\(count)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if count == nil {
                    Spacer(minLength: 4)
                }
            }
            if let note {
                Text(LocalizedStringKey(note))
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Инспектор

struct DrawerHeader: View {
    var crumbs: String
    var title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(crumbs)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("drawer-crumbs")
            Text(title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("drawer-title")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DrawerNotice: View {
    var blocked: Bool
    var title: String
    var text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: blocked ? "exclamationmark.triangle" : "questionmark.circle")
                .font(.headline)
                .foregroundStyle(blocked ? Color.red : Color.orange)
            if let text {
                Text(text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Письмо и задача

struct MailHitActions: View {
    @ObservedObject var model: AvedoModel
    var hit: ChannelHit

    var body: some View {
        let emptyTitle = hit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let noCard = model.card(model.place.cardID ?? "") == nil
        HStack {
            Button("Задача") {
                model.createTask(from: hit)
            }
            .buttonStyle(.bordered)
            .disabled(emptyTitle)
            .help(emptyTitle
                ? "У письма нет темы — задачу не создать"
                : "Создать задачу из письма")
            .accessibilityIdentifier("mail-task-\(hit.id)")
            Button("Привязать") {
                if let cardID = model.place.cardID {
                    model.bindMail(cardID, hit: hit)
                }
            }
            .buttonStyle(.bordered)
            .disabled(noCard)
            .help(noCard
                ? "Сначала откройте или выберите карточку задачи"
                : "Привязать письмо к открытой задаче")
            .accessibilityIdentifier("mail-bind-\(hit.id)")
        }
    }
}

// MARK: - Задачи: добавление и зона сброса

struct InlineTaskAdder: View {
    @Binding var text: String
    var identifier: String
    var onSubmit: () -> Void
    var onCancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Название задачи", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onAppear { focused = true }
                .onSubmit { onSubmit() }
                .onExitCommand { onCancel() }
                .accessibilityIdentifier(identifier)
            Text("Enter — создать")
                .font(.caption)
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
    }
}

struct DropZone: ViewModifier {
    var onDrop: (String) -> Void
    @AvedoState private var targeted = false

    func body(content: Content) -> some View {
        content
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(targeted ? Color.accentColor : Color.clear, lineWidth: 2)
            }
            .dropDestination(for: String.self) { items, _ in
                guard let id = items.first else { return false }
                onDrop(id)
                return true
            } isTargeted: { targeted = $0 }
    }
}

extension View {
    func dropZone(_ onDrop: @escaping (String) -> Void) -> some View {
        modifier(DropZone(onDrop: onDrop))
    }
}

// MARK: - Меню «⋯»

struct EllipsisMenu<Content: View>: View {
    var label: String
    var identifier: String
    var framed: Bool
    let content: Content

    init(label: String, identifier: String, framed: Bool = true, @ViewBuilder content: () -> Content) {
        self.label = label
        self.identifier = identifier
        self.framed = framed
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            if framed {
                Image(systemName: "ellipsis")
                    .frame(width: 24, height: 16)
            } else {
                Image(systemName: "ellipsis")
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Склонения

enum Plural {
    private static var isEnglish: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
    }

    private static let english: [String: String] = [
        "объект": "object",
        "узел": "node",
        "артефакт": "artifact",
        "проект": "project",
        "заметка": "note",
        "человек": "person",
        "компания": "company",
        "задача": "task",
        "день": "day",
        "письмо": "message",
        "встреча": "meeting",
        "событие": "event",
    ]

    static func word(_ count: Int, one: String, few: String, many: String) -> String {
        if isEnglish {
            let base = english[one] ?? one
            return count == 1 ? base : base + "s"
        }
        let tail = count % 100
        if (11 ... 14).contains(tail) { return many }
        switch count % 10 {
        case 1: return one
        case 2, 3, 4: return few
        default: return many
        }
    }

    static func objects(_ count: Int) -> String {
        "\(count) " + word(count, one: "объект", few: "объекта", many: "объектов")
    }

    static func tasks(_ count: Int) -> String {
        "\(count) " + word(count, one: "задача", few: "задачи", many: "задач")
    }

    /// «Нет событий», «1 событие», «2 события», «5 событий»; в английской локали — «N events».
    static func events(_ count: Int) -> String {
        if count == 0 { return deskLocalized("Нет событий") }
        return "\(count) " + word(count, one: "событие", few: "события", many: "событий")
    }
}

// MARK: - Справочники

struct DirectoryHeaderCell: View {
    var title: String
    var width: CGFloat?
    var alignment: Alignment

    init(_ title: String, width: CGFloat? = nil, alignment: Alignment = .leading) {
        self.title = title
        self.width = width
        self.alignment = alignment
    }

    var body: some View {
        if let width {
            Text(LocalizedStringKey(title))
                .frame(width: width, alignment: alignment)
        } else {
            Text(LocalizedStringKey(title))
                .frame(maxWidth: .infinity, alignment: alignment)
        }
    }
}

/// Заглушка пустого состояния, совместимая с macOS 13 (ContentUnavailableView
/// появился только в macOS 14).
struct AvedoPlaceholder: View {
    var title: String
    var systemImage: String? = nil
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(LocalizedStringKey(title))
                .font(.headline)
                .multilineTextAlignment(.center)
            if let message {
                Text(LocalizedStringKey(message))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            if let actionTitle, let action {
                Button(LocalizedStringKey(actionTitle), action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .padding(24)
    }
}

struct DirectoryEmptyState: View {
    var title: String
    var systemImage: String
    var description: String? = nil

    var body: some View {
        AvedoPlaceholder(title: title, systemImage: systemImage, message: description)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DirectoryScaffold<Item: Identifiable, Controls: View, Header: View, Row: View, Empty: View>: View {
    var items: [Item]
    var hasMore: Bool = false
    var onLoadMore: (() -> Void)?
    let controls: Controls
    let header: Header
    let row: (Item) -> Row
    let empty: Empty

    init(
        items: [Item],
        hasMore: Bool = false,
        onLoadMore: (() -> Void)? = nil,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder header: () -> Header,
        @ViewBuilder row: @escaping (Item) -> Row,
        @ViewBuilder empty: () -> Empty
    ) {
        self.items = items
        self.hasMore = hasMore
        self.onLoadMore = onLoadMore
        self.controls = controls()
        self.header = header()
        self.row = row
        self.empty = empty()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AvedoSpacing.section) {
            controls
            header
            Divider()
            if items.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            row(item)
                            Divider()
                        }
                        if hasMore, let onLoadMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .controlSize(.small)
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .onAppear { onLoadMore() }
                            .accessibilityIdentifier("directory-load-more")
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, AvedoSpacing.page)
        .padding(.top, 4)
        .padding(.bottom, AvedoSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

enum DirectoryCache {
    static func companyNames(_ companies: [Company]) -> [String: String] {
        var names: [String: String] = [:]
        for company in companies where names[company.id] == nil {
            names[company.id] = company.name
        }
        return names
    }
}

// MARK: - Формы справочников

enum PersonFieldsForm {
    @MainActor
    @ViewBuilder
    static func content(
        model: AvedoModel,
        name: Binding<String>,
        kind: Binding<PersonKind>,
        email: Binding<String>,
        phone: Binding<String>,
        note: Binding<String>,
        companyID: Binding<String>,
        prefix: String,
        companyPlaceholder: String,
        companyBeforeContacts: Bool,
        noteLines: ClosedRange<Int>,
        emailError: String? = nil,
        phoneError: String? = nil
    ) -> some View {
        TextField("Имя", text: name)
            .accessibilityIdentifier("\(prefix)-name")
        Picker("Тип", selection: kind) {
            ForEach(PersonKind.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .accessibilityIdentifier("\(prefix)-kind")
        if companyBeforeContacts {
            companyPicker(model: model, companyID: companyID, prefix: prefix, placeholder: companyPlaceholder)
        }
        TextField("Почта", text: email)
            .accessibilityIdentifier("\(prefix)-email")
        if let emailError {
            Text(emailError)
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(prefix)-email-error")
        }
        TextField("Телефон", text: phone)
            .accessibilityIdentifier("\(prefix)-phone")
        if let phoneError {
            Text(phoneError)
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(prefix)-phone-error")
        }
        if !companyBeforeContacts {
            companyPicker(model: model, companyID: companyID, prefix: prefix, placeholder: companyPlaceholder)
        }
        TextField("Заметка", text: note, axis: .vertical)
            .lineLimit(noteLines)
            .accessibilityIdentifier("\(prefix)-note")
    }

    @MainActor
    private static func companyPicker(
        model: AvedoModel,
        companyID: Binding<String>,
        prefix: String,
        placeholder: String
    ) -> some View {
        LabeledContent("Компания") {
            CompanySearchPicker(
                model: model,
                companyID: companyID,
                prefix: prefix,
                placeholder: placeholder,
                label: "Компания"
            )
        }
    }
}

/// Поле выбора компании с поиском: ввод фильтрует справочник «Компании»,
/// а для незнакомого названия в том же списке появляется строка создания.
struct CompanySearchPicker: View {
    @ObservedObject var model: AvedoModel
    @Binding var companyID: String
    let prefix: String
    let placeholder: String
    var defaultKind: CompanyKind = .other
    var label: String = "Компания"

    @AvedoState private var query = ""
    @AvedoState private var debouncedQuery = ""
    @AvedoState private var visibleLimit = AvedoPaging.pickerPageSize
    @AvedoState private var open = false
    @AvedoState private var creating = false
    @AvedoState private var newKind: CompanyKind = .other
    @FocusState private var focused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedName: String {
        model.companies.first { $0.id == companyID }?.name ?? placeholder
    }

    private var page: DirectoryPage<Company> {
        model.companyPage(
            query: debouncedQuery,
            offset: 0,
            limit: visibleLimit,
            alphabetical: true
        )
    }

    private var matches: [Company] {
        page.items
    }

    private var hasExactMatch: Bool {
        model.hasCompany(named: trimmedQuery)
    }

    private var listHeight: CGFloat {
        let rows = max(matches.count + (trimmedQuery.isEmpty ? 1 : 0) + (page.hasMore ? 1 : 0), 1)
        return min(CGFloat(rows) * 26 + 8, 150)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("", text: $query, prompt: Text(selectedName))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .accessibilityLabel(label)
                .accessibilityIdentifier("\(prefix)-company-search")
                .onChange(of: focused) { isFocused in
                    if isFocused {
                        open = true
                        query = ""
                        debouncedQuery = ""
                        visibleLimit = AvedoPaging.pickerPageSize
                        creating = false
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            if !focused, !creating {
                                open = false
                                query = ""
                                debouncedQuery = ""
                            }
                        }
                    }
                }
                .onExitCommand {
                    open = false
                    creating = false
                    query = ""
                    debouncedQuery = ""
                    focused = false
                }
                .task(id: query) {
                    guard query != debouncedQuery else { return }
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    guard !Task.isCancelled else { return }
                    debouncedQuery = query
                    visibleLimit = AvedoPaging.pickerPageSize
                }
            if open {
                dropdown
            }
        }
    }

    private var dropdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if trimmedQuery.isEmpty {
                        optionRow(title: placeholder, detail: nil) {
                            select("")
                        }
                        .accessibilityIdentifier("\(prefix)-company-clear")
                    }
                    ForEach(matches) { company in
                        optionRow(title: company.name, detail: company.kind.title) {
                            select(company.id)
                        }
                        .accessibilityIdentifier("\(prefix)-company-option-\(company.id)")
                    }
                    if page.hasMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .onAppear {
                            visibleLimit += AvedoPaging.pickerPageSize
                        }
                        .accessibilityIdentifier("\(prefix)-company-load-more")
                    }
                    if matches.isEmpty, !trimmedQuery.isEmpty, !page.hasMore {
                        Text("Совпадений нет")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                }
            }
            .frame(height: listHeight)
            if !trimmedQuery.isEmpty, !hasExactMatch {
                Divider()
                if creating {
                    createRow
                } else {
                    Button {
                        newKind = defaultKind
                        creating = true
                    } label: {
                        Label("Создать компанию «\(trimmedQuery)»", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(prefix)-company-create")
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(nsColor: .separatorColor))
        )
        .accessibilityIdentifier("\(prefix)-company-list")
    }

    private var createRow: some View {
        HStack(spacing: 6) {
            Picker("Тип", selection: $newKind) {
                ForEach(CompanyKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            .accessibilityIdentifier("\(prefix)-company-new-kind")
            Button("Создать") {
                guard let id = model.addCompany(name: trimmedQuery, kind: newKind) else { return }
                select(id)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityIdentifier("\(prefix)-company-new-add")
            Button("Отмена") {
                creating = false
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private func optionRow(title: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func select(_ id: String) {
        companyID = id
        query = ""
        open = false
        creating = false
        focused = false
    }
}

/// Поиск по списку строковых вариантов (связи в окне задачи).
struct SearchableOptionField: View {
    let options: [String]
    let placeholder: String
    let identifier: String
    let onSelect: (String) -> Void

    @AvedoState private var query = ""
    @AvedoState private var open = false
    @FocusState private var focused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matches: [String] {
        guard !trimmedQuery.isEmpty else { return options }
        return options.filter { $0.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("", text: $query, prompt: Text(LocalizedStringKey(placeholder)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .focused($focused)
                .disabled(options.isEmpty)
                .accessibilityIdentifier(identifier)
                .onChange(of: focused) { isFocused in
                    if isFocused {
                        open = true
                        query = ""
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            if !focused {
                                open = false
                                query = ""
                            }
                        }
                    }
                }
                .onExitCommand {
                    open = false
                    query = ""
                    focused = false
                }
            if open, !options.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if matches.isEmpty {
                        Text("Ничего не найдено")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(matches, id: \.self) { option in
                                    Button {
                                        onSelect(option)
                                        query = ""
                                        open = false
                                        focused = false
                                    } label: {
                                        Text(option)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(height: min(CGFloat(matches.count) * 26 + 8, 150))
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor))
                )
            }
        }
    }
}

enum CompanyFieldsForm {
    @ViewBuilder
    static func content(
        name: Binding<String>,
        kind: Binding<CompanyKind>,
        email: Binding<String>,
        phone: Binding<String>,
        note: Binding<String>,
        prefix: String,
        noteLines: ClosedRange<Int>,
        emailError: String? = nil,
        phoneError: String? = nil
    ) -> some View {
        TextField("Название", text: name)
            .accessibilityIdentifier("\(prefix)-name")
        Picker("Тип", selection: kind) {
            ForEach(CompanyKind.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .accessibilityIdentifier("\(prefix)-kind")
        TextField("Почта", text: email)
            .accessibilityIdentifier("\(prefix)-email")
        if let emailError {
            Text(emailError)
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(prefix)-email-error")
        }
        TextField("Телефон", text: phone)
            .accessibilityIdentifier("\(prefix)-phone")
        if let phoneError {
            Text(phoneError)
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(prefix)-phone-error")
        }
        TextField("Заметка", text: note, axis: .vertical)
            .lineLimit(noteLines)
            .accessibilityIdentifier("\(prefix)-note")
    }
}
