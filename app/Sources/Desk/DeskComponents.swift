import DeskCore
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
                Text(title)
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
                Text(note)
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
    @ObservedObject var model: DeskModel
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
    @State private var targeted = false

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
    static func word(_ count: Int, one: String, few: String, many: String) -> String {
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

    static func nodes(_ count: Int) -> String {
        "\(count) " + word(count, one: "узел", few: "узла", many: "узлов")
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
            Text(title)
                .frame(width: width, alignment: alignment)
        } else {
            Text(title)
                .frame(maxWidth: .infinity, alignment: alignment)
        }
    }
}

struct DirectoryEmptyState: View {
    var title: String
    var systemImage: String
    var description: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DirectoryScaffold<Item: Identifiable, Controls: View, Header: View, Row: View, Empty: View>: View {
    var items: [Item]
    let controls: Controls
    let header: Header
    let row: (Item) -> Row
    let empty: Empty

    init(
        items: [Item],
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder header: () -> Header,
        @ViewBuilder row: @escaping (Item) -> Row,
        @ViewBuilder empty: () -> Empty
    ) {
        self.items = items
        self.controls = controls()
        self.header = header()
        self.row = row
        self.empty = empty()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 16)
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
        model: DeskModel,
        name: Binding<String>,
        kind: Binding<PersonKind>,
        email: Binding<String>,
        phone: Binding<String>,
        note: Binding<String>,
        companyID: Binding<String>,
        prefix: String,
        companyPlaceholder: String,
        companyBeforeContacts: Bool,
        noteLines: ClosedRange<Int>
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
        TextField("Телефон", text: phone)
            .accessibilityIdentifier("\(prefix)-phone")
        if !companyBeforeContacts {
            companyPicker(model: model, companyID: companyID, prefix: prefix, placeholder: companyPlaceholder)
        }
        TextField("Заметка", text: note, axis: .vertical)
            .lineLimit(noteLines)
            .accessibilityIdentifier("\(prefix)-note")
    }

    @MainActor
    private static func companyPicker(
        model: DeskModel,
        companyID: Binding<String>,
        prefix: String,
        placeholder: String
    ) -> some View {
        Picker("Компания", selection: companyID) {
            Text(placeholder).tag("")
            ForEach(model.companies) { company in
                Text(company.name).tag(company.id)
            }
        }
        .accessibilityIdentifier("\(prefix)-company")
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
        noteLines: ClosedRange<Int>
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
        TextField("Телефон", text: phone)
            .accessibilityIdentifier("\(prefix)-phone")
        TextField("Заметка", text: note, axis: .vertical)
            .lineLimit(noteLines)
            .accessibilityIdentifier("\(prefix)-note")
    }
}
