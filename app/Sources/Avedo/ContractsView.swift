import AvedoCore
import SwiftUI

struct ContractsView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var page: ContractNode?
    @AvedoState private var newContractTitle = ""
    @AvedoState private var query = ""
    @AvedoState private var visibleLimit = AvedoPaging.listPageSize

    private enum Columns {
        static let participants: CGFloat = 232
        static let documents: CGFloat = 86
        static let epics: CGFloat = 56
        static let artifacts: CGFloat = 78
        static let menu: CGFloat = 24
    }

    var body: some View {
        let page = model.contractPage(query: query, offset: 0, limit: visibleLimit)
        return DirectoryScaffold(
            items: page.items,
            hasMore: page.hasMore,
            onLoadMore: { visibleLimit += AvedoPaging.listPageSize },
            controls: { controls },
            header: { headerRow },
            row: { node in
                row(node)
            },
            empty: { emptyState }
        )
        .onChange(of: query) { _ in
            visibleLimit = AvedoPaging.listPageSize
        }
        .sheet(item: $page) { node in
            ContractPage(model: model, node: node)
        }
        .onAppear { consumeOpenTarget() }
        .onChange(of: model.openContractID) { _ in consumeOpenTarget() }
    }

    private func consumeOpenTarget() {
        guard let id = model.takeOpenContractID(),
              let node = model.contractCard(id) else { return }
        page = node
    }

    private var controls: some View {
        HStack(spacing: 10) {
            DirectorySearchField(
                text: $query,
                prompt: "Поиск проекта, участника, документа",
                identifier: "contract-search",
                accessibilityLabel: "Поиск проектов"
            )
            Spacer(minLength: 8)
            TextField("Номер или название проекта", text: $newContractTitle)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .accessibilityIdentifier("contract-new-name")
            Button("+ Проект") {
                if model.addContract(title: newContractTitle) != nil {
                    newContractTitle = ""
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(newContractTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help(newContractTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Впишите название проекта"
                : "Добавить проект")
            .accessibilityIdentifier("contract-add")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Проект")
            DirectoryHeaderCell("Участники", width: Columns.participants)
            DirectoryHeaderCell("Документы", width: Columns.documents, alignment: .trailing)
            DirectoryHeaderCell("Эпики", width: Columns.epics, alignment: .trailing)
            DirectoryHeaderCell("Артефакты", width: Columns.artifacts, alignment: .trailing)
            DirectoryHeaderCell("", width: Columns.menu, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var emptyState: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AvedoPlaceholder(title: "Проектов пока нет", systemImage: "doc.text")
        } else {
            AvedoPlaceholder(
                title: "Ничего не найдено",
                systemImage: "magnifyingglass",
                actionTitle: "Очистить поиск",
                action: { query = "" }
            )
        }
    }

    private func row(_ node: ContractNode) -> some View {
        let counts = model.contractChildCounts(node.id)
        let artifacts = model.contractArtifactCount(node.id)
        return HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                Text(node.title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            participantsCell(node)
                .frame(width: Columns.participants, alignment: .leading)
            DirectoryCountText(count: counts.documents, symbol: "doc.on.doc")
                .frame(width: Columns.documents, alignment: .trailing)
                .help(documentsHelp(node))
            DirectoryCountText(count: counts.epics)
                .frame(width: Columns.epics, alignment: .trailing)
                .help(epicsHelp(node))
            DirectoryCountText(count: artifacts, symbol: "paperclip")
                .frame(width: Columns.artifacts, alignment: .trailing)
                .help(artifactsHelp(node, total: artifacts))
            EllipsisMenu(label: "Действия с \(node.title)", identifier: "contract-menu-\(node.id)") {
                Button("Открыть") {
                    page = node
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteContractNode(node.id)
                }
            }
            .frame(width: Columns.menu, alignment: .center)
        }
        .font(.callout)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { page = node }
        .help("Открыть карточку проекта")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contract-\(node.id)")
    }

    @ViewBuilder
    private func participantsCell(_ node: ContractNode) -> some View {
        let entries = participantEntries(node)
        if entries.isEmpty {
            Text("Без участников")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        } else {
            HStack(spacing: 7) {
                HStack(spacing: 3) {
                    ForEach(Array(entries.prefix(3))) { entry in
                        AvedoAvatar(
                            imageName: entry.avatar,
                            name: entry.name,
                            isCompany: entry.participant.kind == .company,
                            size: 20
                        )
                    }
                }
                Text(verbatim: model.projectParticipantSummary(node))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .help(entries.map(\.name).joined(separator: ", "))
        }
    }

    private func participantEntries(_ node: ContractNode) -> [ParticipantEntry] {
        node.participants.compactMap { participant in
            guard let name = model.projectParticipantName(participant) else { return nil }
            let avatar: String?
            switch participant.kind {
            case .company:
                avatar = model.company(participant.entityID)?.avatar
            case .person:
                avatar = model.people.first { $0.id == participant.entityID }?.avatar
            }
            return ParticipantEntry(participant: participant, name: name, avatar: avatar)
        }
    }

    private func documentsHelp(_ node: ContractNode) -> String {
        let titles = node.children.filter { $0.kind.isDocument }.map(\.title)
        return titles.isEmpty ? deskLocalized("Документов нет") : titles.joined(separator: ", ")
    }

    private func epicsHelp(_ node: ContractNode) -> String {
        let titles = node.children.filter { $0.kind == .epic }.map(\.title)
        return titles.isEmpty ? deskLocalized("Эпиков нет") : titles.joined(separator: ", ")
    }

    private func artifactsHelp(_ node: ContractNode, total: Int) -> String {
        guard total > 0 else { return deskLocalized("Артефактов нет") }
        let docs = node.children.filter { $0.kind.isDocument }.reduce(0) { $0 + $1.artifacts.count }
        let epics = node.children.filter { $0.kind == .epic }.reduce(0) { $0 + $1.artifacts.count }
        return String(
            format: deskLocalized("Проект: %d · документы: %d · эпики: %d"),
            node.artifacts.count,
            docs,
            epics
        )
    }
}

private struct ParticipantEntry: Identifiable {
    let participant: ProjectParticipant
    let name: String
    let avatar: String?

    var id: String { participant.id }
}

struct ContractPage: View {
    @ObservedObject var model: AvedoModel
    var node: ContractNode
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var title: String
    @AvedoState private var participants: [ProjectParticipant]
    @AvedoState private var newDocumentKind: ContractNodeKind = .amendment
    @AvedoState private var newDocumentTitle = ""
    @AvedoState private var newEpicTitle = ""
    @AvedoState private var artifactsTarget = ""
    @AvedoState private var showsAddDocument = false
    @AvedoState private var showsAddEpic = false
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, node: ContractNode, initialArtifactsTarget: String = "") {
        self.model = model
        self.node = node
        _title = AvedoState(initialValue: node.title)
        _participants = AvedoState(initialValue: node.participants)
        _artifactsTarget = AvedoState(initialValue: initialArtifactsTarget)
    }

    private var current: ContractNode {
        model.contractCard(node.id) ?? node
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationReason: String? {
        if trimmedTitle.isEmpty { return deskLocalized("Впишите название проекта") }
        if model.cleanedProjectParticipants(participants).count != participants.count {
            return deskLocalized("Выберите участников проекта.")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    private var needsSave: Bool {
        guard canSave else { return false }
        return current.title != trimmedTitle
            || current.participants != model.cleanedProjectParticipants(participants)
    }

    var body: some View {
        let current = self.current
        let documents = current.children.filter { $0.kind.isDocument }
        let epics = current.children.filter { $0.kind == .epic }
        let artifactOptions = artifactNodeOptions(current)
        let artifactTarget = artifactOptions.first { $0.id == artifactsTarget }
        let artifactLinks = artifactTarget.map { model.artifactLinks(for: $0) }
            ?? model.artifactLinks(for: current)
        VStack(alignment: .leading, spacing: 12) {
            header(current)
            ScrollView {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        ProjectParticipantsSection(model: model, participants: $participants)
                        artifactsBlock(
                            root: current,
                            options: artifactOptions,
                            targetNodeID: artifactTarget?.id,
                            links: artifactLinks
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 12) {
                        documentsBlock(documents)
                        epicsBlock(epics)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .frame(minWidth: 820, minHeight: 620, alignment: .topLeading)
        .accessibilityIdentifier("contract-page-\(node.id)")
        .onChange(of: title) { _ in schedule() }
        .onChange(of: participants) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func header(_ current: ContractNode) -> some View {
        HStack(alignment: .center, spacing: 9) {
            DirectoryTitleField(
                text: $title,
                placeholder: "Название проекта",
                identifier: "contract-page-name"
            )
            AvedoAutosaveFeedback(
                state: autosave.state,
                canUndo: autosave.canUndo,
                identifier: "contract-page",
                onUndo: { undo() }
            )
            DirectoryTag(title: current.kind.title)
            Button("Закрыть") { close() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("contract-page-close")
        }
        .padding(.bottom, 4)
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
        let previous = current
        guard model.updateContract(current.id, title: trimmedTitle, participants: participants),
              let after = model.contractCard(current.id) else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.contractCard(current.id)) { node in
                model.updateContract(node.id, title: node.title, participants: node.participants)
            }
            if restored {
                title = previous.title
                participants = previous.participants
            }
            return restored
        })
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

    /// Все вложенные узлы договора (документы, эпики и их потомки) для выбора цели секции «Артефакты».
    private func artifactNodeOptions(_ root: ContractNode) -> [ContractNode] {
        var result: [ContractNode] = []
        func walk(_ nodes: [ContractNode]) {
            for node in nodes {
                result.append(node)
                walk(node.children)
            }
        }
        walk(root.children)
        return result
    }

    private func artifactsBlock(
        root: ContractNode,
        options: [ContractNode],
        targetNodeID: String?,
        links: [ArtifactLink]
    ) -> some View {
        PanelBox(title: "Артефакты", count: links.isEmpty ? nil : links.count) {
            VStack(alignment: .leading, spacing: 8) {
                if !options.isEmpty {
                    Picker("Артефакты для", selection: $artifactsTarget) {
                        Text("Проект: \(root.title)").tag("")
                        ForEach(options) { node in
                            Text("\(node.kind.title): \(node.title)").tag(node.id)
                        }
                    }
                    .accessibilityIdentifier("contract-artifacts-target")
                }
                ArtifactsSectionView(
                    model: model,
                    links: links,
                    notice: model.artifactsNotice,
                    showsTitle: false,
                    bind: { link in
                        model.bindArtifact(toContract: root.id, nodeID: targetNodeID, link: link)
                    },
                    unbind: { artifactID in
                        model.unbindArtifact(
                            fromContract: root.id,
                            nodeID: targetNodeID,
                            artifactID: artifactID
                        )
                    }
                )
            }
        }
        .accessibilityIdentifier("contract-artifacts")
    }

    private func documentsBlock(_ documents: [ContractNode]) -> some View {
        PanelBox(title: "Документы", count: documents.isEmpty ? nil : documents.count) {
            VStack(alignment: .leading, spacing: 6) {
                if documents.isEmpty {
                    Text("Доп. соглашений, приложений и рабочих заданий пока нет.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(documents) { node in
                        documentRow(node)
                        Divider()
                    }
                }
                Button {
                    showsAddDocument.toggle()
                } label: {
                    Label("Добавить документ", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("contract-document-toggle")
                if showsAddDocument {
                    HStack(spacing: 8) {
                        Picker("Вид", selection: $newDocumentKind) {
                            ForEach(ContractNodeKind.documentKinds) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                        .accessibilityLabel("Вид документа")
                        .accessibilityIdentifier("contract-document-kind")
                        TextField("Номер или название", text: $newDocumentTitle)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 300)
                            .accessibilityIdentifier("contract-add-name")
                        Button("Добавить") {
                            if model.addContractChild(parentID: current.id, kind: newDocumentKind, title: newDocumentTitle) != nil {
                                newDocumentTitle = ""
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(newDocumentTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help(newDocumentTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Впишите номер или название документа"
                            : "Добавить документ к проекту")
                        .accessibilityIdentifier("contract-add-document")
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func documentRow(_ node: ContractNode) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol(for: node.kind))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            Text(node.kind.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 104, alignment: .leading)
                .lineLimit(1)
            nodeTitle(node)
            if !node.artifacts.isEmpty {
                Label("\(node.artifacts.count)", systemImage: "paperclip")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Артефактов: \(node.artifacts.count)")
            }
            Spacer(minLength: 8)
            nodeMenu(node)
        }
        .padding(.vertical, 3)
    }

    private func epicsBlock(_ epics: [ContractNode]) -> some View {
        PanelBox(title: "Эпики", count: epics.isEmpty ? nil : epics.count) {
            VStack(alignment: .leading, spacing: 6) {
                if epics.isEmpty {
                    Text("Эпиков пока нет.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(epics) { node in
                        epicRow(node)
                        Divider()
                    }
                }
                Button {
                    showsAddEpic.toggle()
                } label: {
                    Label("Добавить эпик", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("epic-toggle")
                if showsAddEpic {
                    HStack(spacing: 8) {
                        TextField("Название эпика", text: $newEpicTitle)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 300)
                            .accessibilityIdentifier("epic-new-name")
                        Button("Добавить") {
                            if model.addContractChild(parentID: current.id, kind: .epic, title: newEpicTitle) != nil {
                                newEpicTitle = ""
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(newEpicTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help(newEpicTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Впишите название эпика"
                            : "Добавить эпик к проекту")
                        .accessibilityIdentifier("epic-add")
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func epicRow(_ node: ContractNode) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            nodeTitle(node)
            if !node.artifacts.isEmpty {
                Label("\(node.artifacts.count)", systemImage: "paperclip")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Артефактов: \(node.artifacts.count)")
            }
            Spacer(minLength: 8)
            Text("эпик")
                .font(.caption)
                .foregroundStyle(.secondary)
            nodeMenu(node)
        }
        .padding(.vertical, 3)
    }

    private func nodeTitle(_ node: ContractNode) -> some View {
        Text(node.title)
            .accessibilityIdentifier("contract-node-\(node.id)")
    }

    private func nodeMenu(_ node: ContractNode) -> some View {
        EllipsisMenu(
            label: "Действия с \(node.title)",
            identifier: "contract-node-menu-\(node.id)",
            framed: false
        ) {
            Button("Удалить", role: .destructive) {
                model.deleteContractNode(node.id)
            }
        }
    }

    private func symbol(for kind: ContractNodeKind) -> String {
        switch kind {
        case .contract: "doc.text"
        case .amendment: "doc.on.doc"
        case .appendix: "paperclip"
        case .epic: "square.stack.3d.up"
        case .work: "checklist"
        }
    }
}
