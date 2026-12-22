import DeskCore
import SwiftUI

struct DrawerView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                agentState
                memoryBlock
                channelBlock
                switch model.selection {
                case .decision(let id):
                    if let decision = model.decision(id) {
                        decisionBody(decision)
                    }
                case .node(let id):
                    if let node = model.node(id) {
                        NodeEditor(model: model, node: node)
                            .id(node.id)
                    }
                case .card, .none:
                    dayPlan
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Инспектор")
        .onAppear { model.loadDayPlan() }
    }

    private var dayPlan: some View {
        let plan = model.dayPlan()
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: plan.isToday ? "sun.max.fill" : "calendar.badge.clock")
                    .font(.title3)
                    .foregroundStyle(plan.isToday ? Color(nsColor: .systemOrange) : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("План дня")
                        .font(.title3.weight(.semibold))
                    Text(planTitle(plan))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    model.loadDayPlan()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .help("Перечитать план дня")
                .accessibilityLabel("Обновить план дня")
                .accessibilityIdentifier("day-plan-refresh")
            }
            if plan.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("На сегодня и в ближайшие дни задач и встреч нет.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("day-plan-empty")
            } else {
                if !plan.tasks.isEmpty {
                    planSection(
                        title: "Задачи",
                        symbol: "checklist",
                        color: Color(nsColor: .systemGreen),
                        entries: plan.tasks,
                        opens: true
                    )
                }
                if !plan.meetings.isEmpty {
                    planSection(
                        title: "Встречи",
                        symbol: "calendar",
                        color: Color(nsColor: .systemBlue),
                        entries: plan.meetings,
                        opens: false
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("day-plan")
    }

    private func planSection(
        title: String,
        symbol: String,
        color: Color,
        entries: [DayPlanEntry],
        opens: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(entries.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(color.opacity(0.15), in: Capsule())
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 14)
                    }
                    if opens {
                        Button {
                            model.open(entry.id)
                        } label: {
                            planRow(entry, color: color)
                        }
                        .buttonStyle(.plain)
                        .help(entry.detail)
                        .accessibilityIdentifier("day-plan-task-\(entry.id)")
                    } else {
                        planRow(entry, color: color)
                            .accessibilityIdentifier("day-plan-meeting-\(entry.id)")
                    }
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 3)
                    .padding(.vertical, 8)
            }
        }
    }

    private func planRow(_ entry: DayPlanEntry, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.body)
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if entry.kind != .meeting {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)
            }
        }
        .padding(.vertical, 7)
        .padding(.trailing, 4)
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func planTitle(_ plan: DayPlan) -> String {
        if plan.isToday { return "сегодня" }
        return plan.day.formatted(DeskDateText.longDate)
    }

    @ViewBuilder
    private var agentState: some View {
        if let note = model.agentNote {
            Text(note)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("agent-note")
        }
        if model.agentSession != nil {
            AgentTerminal(text: model.agentOutput) { text in
                model.sendToAgent(text)
            }
            .frame(minHeight: 180)
            .accessibilityIdentifier("agent-terminal")
        }
    }

    @ViewBuilder
    private var memoryBlock: some View {
        if model.memoryHits.isEmpty, model.memoryText == nil, model.memoryStatus == nil {
            EmptyView()
        } else {
            Text("Память")
                .font(.headline)
            if let status = model.memoryStatus {
                Text(status)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("memory-status")
            }
            ForEach(model.memoryHits) { hit in
                Button {
                    model.openMemory(hit.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.title)
                            .foregroundStyle(Color(nsColor: .labelColor))
                        if !hit.excerpt.isEmpty {
                            Text(hit.excerpt)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
            if let note = model.memoryText {
                Text(note.title)
                    .font(.headline)
                    .accessibilityIdentifier("memory-note-title")
                Text(note.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("memory-note")
            }
        }
    }

    @ViewBuilder
    private var channelBlock: some View {
        if model.channelHits.isEmpty, model.channelText == nil, model.channelStatus == nil {
            EmptyView()
        } else {
            Text("Письма и чаты")
                .font(.headline)
            if let status = model.channelStatus {
                Text(status)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("channel-status")
            }
            ForEach(model.channelHits) { hit in
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        model.openChannel(hit.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.kind.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(hit.title)
                                .foregroundStyle(Color(nsColor: .labelColor))
                            if !hit.excerpt.isEmpty {
                                Text(hit.excerpt)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    if hit.kind == .mail {
                        MailHitActions(model: model, hit: hit)
                    }
                }
            }
            if let note = model.channelText {
                Text(note.title)
                    .font(.headline)
                    .accessibilityIdentifier("channel-title")
                Text(note.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("channel-text")
            }
        }
    }

    @ViewBuilder
    private func decisionBody(_ decision: Decision) -> some View {
        DrawerHeader(crumbs: "Решение · \(decision.id)", title: decision.title)
        if let answer = model.answers[decision.id] {
            DrawerNotice(blocked: false, title: "Ваш ответ", text: answer)
        } else if decision.blocked {
            DrawerNotice(
                blocked: true,
                title: "Нет денег у провайдера",
                text: "Пока счёт пуст, возвращать сборку в очередь рано."
            )
            options(decision)
        } else {
            DrawerNotice(blocked: false, title: "Нужен ваш выбор", text: nil)
            options(decision)
        }
        Text("Ответ записывается в файл решения. Карточка в рабочей системе не двигается, письмо не отправляется.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func options(_ decision: Decision) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(decision.options, id: \.self) { option in
                Button {
                    model.answer(decision.id, option)
                } label: {
                    Text(option)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("answer-\(decision.id)")
            }
        }
    }
}

private struct NodeEditor: View {
    @ObservedObject var model: DeskModel
    var node: TreeNode
    @DeskState private var nameDraft: String
    @DeskState private var confirmDelete = false

    init(model: DeskModel, node: TreeNode) {
        self.model = model
        self.node = node
        _nameDraft = DeskState(initialValue: node.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NodeSummary(model: model, node: node)
            nameEditor
            parentPicker
            deleteControl
        }
    }

    private var nameEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Название")
                .font(.headline)
            TextField("Название", text: $nameDraft)
                .accessibilityIdentifier("tree-name")
            Button("Сохранить название") {
                model.renameNode(node.id, to: nameDraft)
            }
            .buttonStyle(.bordered)
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("tree-rename")
        }
    }

    private var parentPicker: some View {
        Picker("Родитель", selection: parentSelection) {
            Text("Корень").tag("")
            ForEach(model.moveDestinations(for: node.id)) { destination in
                Text(destination.title).tag(destination.id)
            }
        }
        .accessibilityIdentifier("tree-parent")
    }

    private var parentSelection: Binding<String> {
        Binding(
            get: { model.structuralParent(of: node.id) ?? "" },
            set: { newValue in
                model.moveNode(node.id, toParent: newValue.isEmpty ? nil : newValue)
            }
        )
    }

    @ViewBuilder
    private var deleteControl: some View {
        if node.children.isEmpty {
            deleteButton { confirmDelete = true }
                .confirmationDialog(
                    "Удалить «\(node.name)»?",
                    isPresented: $confirmDelete,
                    titleVisibility: .visible
                ) {
                    Button("Удалить", role: .destructive) {
                        model.deleteNode(node.id)
                    }
                    Button("Оставить", role: .cancel) {}
                } message: {
                    Text("Узел исчезнет из дерева.")
                }
        } else {
            Text(DeskModel.childrenBeforeDelete)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tree-children-block")
            deleteButton { model.deleteNode(node.id) }
        }
    }

    private func deleteButton(action: @escaping () -> Void) -> some View {
        Button("Удалить", action: action)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("tree-delete")
    }
}

private struct NodeSummary: View {
    @ObservedObject var model: DeskModel
    var node: TreeNode

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DrawerHeader(crumbs: "desk · \(node.parent ?? node.id)", title: node.name)
            if node.flag == .block {
                DrawerNotice(
                    blocked: true,
                    title: "Нет денег у провайдера",
                    text: "У провайдера кончились деньги. Пока счёт пуст, возвращать эту карточку в очередь бессмысленно: следующая сессия упадёт так же."
                )
            } else if node.flag == .ask {
                DrawerNotice(blocked: false, title: "Ждёт вашего ответа", text: "Откройте это решение в списке «Сегодня».")
            } else {
                Text("По этой ветке сейчас нет вопроса к вам.")
                    .foregroundStyle(.secondary)
            }
            Text("Что делать")
                .font(.headline)
            if node.flag == .block {
                Button("Решить по балансу") {
                    model.open("PROV")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Сессия не запускается") {}
                    .buttonStyle(.bordered)
                    .disabled(true)
                    .help("Агент сам карточку не снимет и сессию не откроет")
            }
            Text("Агент сам карточку не снимет и сессию не откроет.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
