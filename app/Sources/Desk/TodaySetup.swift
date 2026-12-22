import DeskCore
import SwiftUI

private func column<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
    PanelBox(title: title, count: count) {
        content()
    }
}

struct TodayView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            morningFeed
            queues
        }
    }

    private var morningFeed: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Утро")
                    .font(.headline)
                Spacer(minLength: 8)
                Button("Обновить") {
                    model.refreshMorning()
                }
                .accessibilityIdentifier("morning-refresh")
            }
            ForEach(model.morningBlocks()) { block in
                panel(title: block.title, note: block.statusText ?? "") {
                    if block.titles.isEmpty {
                        EmptyView()
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(block.titles.enumerated()), id: \.offset) { index, title in
                                if index > 0 { Divider() }
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "circle")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16, height: 16)
                                    Text(title)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("morning-\(block.id)")
            }
        }
        .onAppear { model.openMorning() }
    }

    @ViewBuilder
    private var queues: some View {
        let shown = model.showManage || model.showProject || model.showMoneySection
        if !shown {
            ContentUnavailableView {
                Label("Очереди «Сегодня» скрыты.", systemImage: "eye.slash")
            } description: {
                Text("Включите управленческие, проектные или финансовые в настройке.")
            } actions: {
                Button("Открыть настройку") {
                    model.show(section: .setup)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            todayColumns
        }
    }

    private var todayColumns: some View {
        HStack(alignment: .top, spacing: 12) {
            if model.showManage {
                queue(
                    title: "Управленческие",
                    note: "Ответ двигает работу. Сам вопрос с доски не снимается.",
                    decisions: model.todayDecisions(in: .manage)
                )
            }
            if model.showProject {
                projectQueue
            }
            if model.showMoneySection {
                queue(
                    title: "Финансовые",
                    note: "Пока нет ставки или часов, стоимость не показывается.",
                    decisions: model.todayDecisions(in: .money)
                )
            }
        }
    }

    private var projectQueue: some View {
        panel(title: "Проектные", note: "Вернувшиеся задачи. Перенос сразу виден на доске и в матрице.") {
            let cards = model.todayCards()
            if cards.isEmpty {
                Text("Сейчас нет вернувшихся и срочных.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        if index > 0 { Divider() }
                        let selected = model.screenShowsChosen(card.id, kind: .card)
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.column == .back ? "Вернулась" : "Квадрант 1")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Text(card.title)
                                    .multilineTextAlignment(.leading)
                                Text("\(card.id) · \(card.column.title)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .background(selected ? Color.accentColor.opacity(0.28) : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.open(card.id) }
                        .onTapGesture(count: 1) { ScreenClick.choose(card.id, kind: .card, model: model) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("today-\(card.id)")
                    }
                }
            }
        }
    }

    private func queue(title: String, note: String, decisions: [Decision]) -> some View {
        panel(title: title, note: note) {
            if decisions.isEmpty {
                Text("В этой очереди пусто.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(decisions.enumerated()), id: \.element.id) { index, decision in
                        if index > 0 { Divider() }
                        DecisionRow(
                            decision: decision,
                            answer: model.answers[decision.id],
                            open: { model.open(decision.id) }
                        )
                    }
                }
            }
        }
    }

    private func panel<Content: View>(title: String, note: String, @ViewBuilder content: () -> Content) -> some View {
        PanelBox(title: title, note: note) {
            content()
        }
    }
}

struct DecisionRow: View {
    var decision: Decision
    var answer: String?
    var open: () -> Void

    var body: some View {
        Button {
            open()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "circle")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(answer == nil ? decision.kind : "Решено")
                        .font(.caption)
                        .foregroundStyle(decision.blocked && answer == nil ? Color.red : Color.orange)
                    Text(decision.title)
                        .multilineTextAlignment(.leading)
                    Text(answer ?? decision.id)
                        .font(.caption.monospaced())
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .help(decision.id)
        .accessibilityLabel(decision.title)
        .accessibilityIdentifier("decision-\(decision.id)")
    }
}

struct SetupView: View {
    @ObservedObject var model: DeskModel
    @State private var argumentText = ""
    @State private var shownCommandID: String?
    @State private var embeddingText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                column("Модель эмбеддингов", count: EmbeddingProvider.allCases.count) {
                    Picker("Модель", selection: $model.embeddingProvider) {
                        ForEach(EmbeddingProvider.allCases, id: \.self) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("embedding-provider")
                    TextField("Имя модели", text: $embeddingText)
                        .accessibilityLabel("Имя модели")
                        .accessibilityIdentifier("embedding-name")
                        .task(id: embeddingText) {
                            if embeddingText == model.embeddingName { return }
                            try? await Task.sleep(for: .milliseconds(500))
                            guard !Task.isCancelled, embeddingText != model.embeddingName else { return }
                            model.embeddingName = embeddingText
                        }
                        .onChange(of: model.embeddingName) { _, value in
                            if embeddingText != value { embeddingText = value }
                        }
                }
                column("Команды", count: model.commands.count) {
                    if model.commands.isEmpty {
                        Text("Список пуст.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Строка", selection: $model.editingCommandID) {
                            ForEach(model.commands) { command in
                                Text(command.title).tag(Optional(command.id))
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .accessibilityIdentifier("agent-command")
                        TextEditor(text: $argumentText)
                            .font(.body)
                            .frame(minHeight: 80)
                            .accessibilityLabel("Флаги команды")
                            .accessibilityIdentifier("agent-arguments")
                            .task(id: argumentText) {
                                try? await Task.sleep(for: .milliseconds(400))
                                guard !Task.isCancelled else { return }
                                model.setCommandArguments(argumentText)
                            }
                    }
                }
                .onAppear {
                    showArguments(for: model.editingCommandID)
                    if embeddingText != model.embeddingName { embeddingText = model.embeddingName }
                }
                .onChange(of: model.editingCommandID) { _, newValue in
                    showArguments(for: newValue)
                }
                column("Что на сегодня", count: WindowCounts.setupTodayRows) {
                    Toggle("Управленческие решения", isOn: $model.showManage)
                        .toggleStyle(.checkbox)
                    Toggle("Проектные: вернувшиеся и квадрант 1", isOn: $model.showProject)
                        .toggleStyle(.checkbox)
                    Toggle("Финансовые: ставка и баланс провайдера", isOn: $model.showMoneySection)
                        .toggleStyle(.checkbox)
                    Toggle("Показывать колонку «Закрыты» на доске", isOn: $model.showClosed)
                        .toggleStyle(.checkbox)
                }
            }
            Text("Задачи, ставки и настройки лежат в файлах стола. Почта и календарь читаются из приложений macOS.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func showArguments(for commandID: String?) {
        guard commandID != shownCommandID else { return }
        shownCommandID = commandID
        let lines = model.commands.first { $0.id == commandID }?.arguments ?? []
        argumentText = lines.joined(separator: "\n")
    }
}

struct AnalyticsView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        let hoursLine = model.hoursLine
        let costLine = model.costLine
        let marginLine = model.marginLine
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                column("Сводка", count: WindowCounts.analyticsSummaryRows) {
                    metric("Договор", value: "—", detail: "номер не подключён")
                    metric("Факт, часы", value: hoursLine.value, detail: hoursLine.detail)
                    metric("По ставкам договора", value: costLine.value, detail: costLine.detail)
                    metric("Разница ставок", value: marginLine.value, detail: marginLine.detail)
                }
                column("Ставка и часы", count: WindowCounts.analyticsRateRows) {
                    rateField("Ставка заказчика", text: $model.clientDraft, prompt: "Заказчик, ₽/ч")
                    rateField("Внутренняя ставка", text: $model.internalDraft, prompt: "Внутренняя, ₽/ч")
                    rateField("Часы за период", text: $model.hoursDraft, prompt: "Часы за период")
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Специалист")
                            Text("Разработка · исполнитель")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                column("Эпики", count: WindowCounts.analyticsEpicRows) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                        Text(costLine.value == Money.notCalculated
                            ? "Ставка не задана, поэтому сумма по эпикам не рассчитана."
                            : "Часы по эпикам не подтянуты: синхронизации нет. Сейчас виден только вписанный итог.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("Стоимость считается здесь и наружу не уходит.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func metric(_ caption: String, value: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: value == Money.notCalculated || value == "—" ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(caption): \(value). \(detail)")
    }

    private func rateField(_ label: String, text: Binding<String>, prompt: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(.secondary)
            TextField(prompt, text: text)
                .accessibilityLabel(label)
        }
    }
}
