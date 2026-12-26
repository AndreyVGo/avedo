import DeskCore
import SwiftUI

struct ContractsView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var page: ContractNode?
    @DeskState private var newContractTitle = ""
    @DeskState private var visibleLimit = DeskPaging.listPageSize

    var body: some View {
        let page = model.contractPage(offset: 0, limit: visibleLimit)
        DirectoryScaffold(
            items: page.items,
            hasMore: page.hasMore,
            onLoadMore: { visibleLimit += DeskPaging.listPageSize },
            controls: { controls },
            header: { headerRow },
            row: { node in
                row(node)
            },
            empty: {
                DirectoryEmptyState(
                    title: "Проектов пока нет",
                    systemImage: "doc.text"
                )
            }
        )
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
        HStack(spacing: 12) {
            TextField("Номер или название проекта", text: $newContractTitle)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)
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
            Spacer(minLength: 8)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Проект")
            DirectoryHeaderCell("Участники", width: 150)
            DirectoryHeaderCell("Документов", width: 78, alignment: .trailing)
            DirectoryHeaderCell("Эпиков", width: 56, alignment: .trailing)
            DirectoryHeaderCell("", width: 24, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func row(_ node: ContractNode) -> some View {
        let counts = model.contractChildCounts(node.id)
        let documents = counts.documents
        let epics = counts.epics
        let summary = model.projectParticipantSummary(node)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(node.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(summary)
                .font(.callout)
                .foregroundStyle(node.participants.isEmpty ? .secondary : Color(nsColor: .labelColor))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
            Text("\(documents)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .trailing)
            Text("\(epics)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
            EllipsisMenu(label: "Действия с \(node.title)", identifier: "contract-menu-\(node.id)") {
                Button("Открыть") {
                    page = node
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteContractNode(node.id)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { page = node }
        .help("Открыть карточку проекта")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contract-\(node.id)")
    }
}

struct ContractPage: View {
    @ObservedObject var model: DeskModel
    var node: ContractNode
    @Environment(\.dismiss) private var dismiss
    @DeskState private var title: String
    @DeskState private var participants: [ProjectParticipant]
    @DeskState private var newDocumentKind: ContractNodeKind = .amendment
    @DeskState private var newDocumentTitle = ""
    @DeskState private var newEpicTitle = ""
    @DeskState private var artifactsTarget = ""
    @StateObject private var autosave = DeskAutosave()

    init(model: DeskModel, node: ContractNode, initialArtifactsTarget: String = "") {
        self.model = model
        self.node = node
        _title = DeskState(initialValue: node.title)
        _participants = DeskState(initialValue: node.participants)
        _artifactsTarget = DeskState(initialValue: initialArtifactsTarget)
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(current.title)
                    .font(.title2.bold())
                Text(current.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                Spacer(minLength: 8)
                DeskAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "contract-page",
                    onUndo: { undo() }
                )
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("contract-page-close")
            }
            PanelBox(title: "Проект") {
                TextField("Название", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("contract-page-name")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ProjectParticipantsSection(model: model, participants: $participants)
                    documentsBlock(documents)
                    epicsBlock(epics)
                    artifactsBlock(
                        root: current,
                        options: artifactOptions,
                        targetNodeID: artifactTarget?.id,
                        links: artifactLinks
                    )
                }
            }
        }
        .padding(16)
        .frame(minWidth: 620, minHeight: 620, alignment: .topLeading)
        .accessibilityIdentifier("contract-page-\(node.id)")
        .onChange(of: title) { _ in schedule() }
        .onChange(of: participants) { _ in schedule() }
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

    private func saveNow() -> DeskAutosaveOutcome {
        guard validationReason == nil else { return .failed(validationReason ?? "") }
        let previous = current
        guard model.updateContract(current.id, title: trimmedTitle, participants: participants),
              let after = model.contractCard(current.id) else { return .saved() }
        let snapshot = DeskAutosaveSnapshot(before: previous, after: after)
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
                    Button("+ Добавить") {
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
                HStack(spacing: 8) {
                    TextField("Название эпика", text: $newEpicTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 300)
                        .accessibilityIdentifier("epic-new-name")
                    Button("+ Эпик") {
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
