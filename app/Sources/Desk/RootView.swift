import AppKit
import DeskCore
import UserNotifications
import SwiftUI

struct RootView: View {
    @ObservedObject var model: DeskModel
    @ObservedObject var updates: AvedoUpdater
    @Environment(\.openWindow) private var openWindow
    @DeskState private var newTaskName = ""
    @DeskState private var sidebarCollapsed = false
    @DeskState private var drawerUserChoice: Bool?
    @DeskState private var showIntro = false
    @AppStorage("avedo.intro.seen") private var introSeen = false

    var body: some View {
        GeometryReader { geometry in
            let drawerHidden = drawerUserChoice ?? (geometry.size.width < 1400)
            VStack(spacing: 0) {
                panel(drawerHidden: drawerHidden)
                Divider()
                HStack(spacing: 0) {
                    if !sidebarCollapsed {
                        SidebarView(model: model)
                        Divider()
                    }
                    sectionBody
                    if !drawerHidden {
                        Divider()
                        DrawerView(model: model)
                            .frame(minWidth: 300, idealWidth: 360, maxWidth: 440)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowAccessor { window in
            MainWindowOpener.shared.attach(window: window) {
                openWindow(id: "main")
            }
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("desk-window")
        .onChange(of: model.taskWindowToken) { token in
            guard token > 0, let id = model.taskWindowID else { return }
            openWindow(id: "task", value: id)
        }
        .onAppear {
            updateDockBadge(model.mailUnreadTotal)
            if !introSeen && !CommandLine.arguments.contains("--render-dir") {
                showIntro = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .avedoShowIntro)) { _ in
            showIntro = true
        }
        .sheet(isPresented: $showIntro) {
            IntroView(model: model)
        }
        .sheet(isPresented: $updates.showsReleaseNotes) {
            if let notes = updates.notes {
                UpdateReleaseNotesView(notes: notes) {
                    updates.dismissReleaseNotes()
                }
            }
        }
        .alert("Обновление", isPresented: $updates.showsNotice) {
            Button("ОК") { updates.dismissNotice() }
        } message: {
            Text(updates.notice ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            updates.appDidBecomeActive()
        }
        .onChange(of: model.mailUnreadTotal) { total in
            updateDockBadge(total)
        }
        .onChange(of: model.mailArrivalToken) { _ in
            notifyArrivedMail()
        }
    }

    private func notifyArrivedMail() {
        for letter in model.mailArrived.prefix(3) {
            let content = UNMutableNotificationContent()
            content.title = letter.subject.isEmpty ? "Новое письмо" : letter.subject
            content.body = letter.sender
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "desk-mail-\(letter.id)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
        }
    }

    private func updateDockBadge(_ total: Int) {
        NSApp.dockTile.badgeLabel = total > 0 ? String(total) : nil
    }

    private func panel(drawerHidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            sidebarCollapsed.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .help(sidebarCollapsed ? "Показать разделы (⌘⌥S)" : "Скрыть разделы (⌘⌥S)")
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .accessibilityLabel(sidebarCollapsed ? "Показать разделы" : "Скрыть разделы")
                    .accessibilityIdentifier("sidebar-toggle")
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            drawerUserChoice = drawerHidden ? false : true
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .help(drawerHidden ? "Показать инспектор (⌘⌥I)" : "Скрыть инспектор (⌘⌥I)")
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .accessibilityLabel(drawerHidden ? "Показать инспектор" : "Скрыть инспектор")
                    .accessibilityIdentifier("drawer-toggle")
                    Spacer(minLength: 8)
                    UpdateHeaderControl(updates: updates)
                }
                searchButton
            }
        }
        .padding(.horizontal, DeskSpacing.page)
        .padding(.vertical, DeskSpacing.row)
    }

    /// Компактная кнопка по центру шапки открывает панель поиска (⌘K).
    private var searchButton: some View {
        Button {
            NotificationCenter.default.post(name: .avedoFocusSearch, object: nil)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text("Поиск…")
                Spacer(minLength: 8)
                Text("⌘K")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 260, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .help("Поиск по задачам, заметкам и письмам (⌘K)")
        .accessibilityLabel("Поиск по задачам, заметкам и письмам")
        .accessibilityIdentifier("search-open")
    }

    private var taskLayoutControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Вид задач", selection: layout) {
                    ForEach(TaskLayout.allCases) { layout in
                        Text(layout.title)
                            .tag(layout)
                            .accessibilityIdentifier("layout-\(layout.rawValue)")
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 280)
                .accessibilityLabel("Вид задач")
                Button {
                    model.showClosed.toggle()
                } label: {
                    Label(model.showClosed ? "Скрыть закрытые" : "Показать закрытые", systemImage: model.showClosed ? "eye.slash" : "eye")
                }
                .buttonStyle(.bordered)
                .help(model.showClosed ? "Скрыть колонку «Закрыты»" : "Показать колонку «Закрыты»")
                .accessibilityIdentifier("toggle-closed")
                if !showsInlineBulkBar {
                    columnMenu
                    quadrantMenu
                }
            }
            if model.place.taskLayout == .tree {
                treeControls
            }
        }
    }

    private var columnMenu: some View {
        Menu("Колонка") {
            if model.screenSelection.kind == .card, !model.screenSelection.isEmpty {
                ForEach(WorkColumn.allCases) { column in
                    Button(column.title) {
                        model.moveSelection(to: column)
                    }
                }
            } else {
                Button("Нет выбранных задач") {}
                    .disabled(true)
            }
        }
        .fixedSize()
        .accessibilityIdentifier("menu-column")
        .help(hasCardSelection ? "Перенести выбранные задачи в колонку" : "Сначала выберите карточку на экране")
    }

    private var hasCardSelection: Bool {
        model.screenSelection.kind == .card && !model.screenSelection.isEmpty
    }

    /// Строка набора видна только в «Задачах», поэтому только там верхние меню набора скрываются.
    private var showsInlineBulkBar: Bool {
        model.place.section == .tasks
            && model.screenSelection.kind == .card
            && model.screenSelection.ids.count > 1
    }

    private var quadrantMenu: some View {
        Menu("Квадрант") {
            if model.screenSelection.kind == .card, !model.screenSelection.isEmpty {
                ForEach(model.quadrants) { quadrant in
                    Button(quadrant.title) {
                        model.setSelectionQuadrant(quadrant.id)
                    }
                }
            } else {
                Button("Нет выбранных задач") {}
                    .disabled(true)
            }
        }
        .fixedSize()
        .accessibilityIdentifier("menu-quadrant")
        .help(hasCardSelection ? "Перевести выбранные задачи в другой квадрант" : "Сначала выберите карточку на экране")
    }

    private var treeControls: some View {
        HStack(spacing: 8) {
            TextField("Название задачи", text: $newTaskName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
                .accessibilityIdentifier("tree-new-name")
            Button("Новая задача") {
                if model.createTask(named: newTaskName) != nil {
                    newTaskName = ""
                }
            }
            .buttonStyle(.bordered)
            .disabled(newTaskName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("tree-create")
            if !showsInlineBulkBar {
                Menu("Родитель") {
                    if model.screenSelection.kind == .card, model.screenSelection.ids.count == 1 {
                        Button("Корень") {
                            model.moveSelection(toParent: nil)
                        }
                        ForEach(model.parentChoices()) { destination in
                            Button(destination.title) {
                                model.moveSelection(toParent: destination.id)
                            }
                        }
                    } else {
                        Button("Выберите одну задачу") {}
                            .disabled(true)
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("menu-parent")
            }
            Spacer(minLength: 0)
        }
    }

    private var layout: Binding<TaskLayout> {
        Binding(
            get: { model.place.taskLayout },
            set: { model.show(layout: $0) }
        )
    }

    private var sectionBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var sectionHeader: some View {
        let section = model.place.section
        let count = WindowCounts.header(model)
        return HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("section-title")
                if section == .today {
                    Text(verbatim: DeskDateText.longDateTitle())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("section-date")
                } else if section != .analytics {
                    Text(WindowCounts.phrase(count))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if section == .today {
                Button {
                    model.loadDayPlan()
                    model.refreshMorning()
                } label: {
                    Label("Обновить", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("morning-refresh")
            }
        }
        .padding(.horizontal, DeskSpacing.page)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var detail: some View {
        switch model.place.section {
        case .today:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TodayView(model: model)
                }
                .padding(DeskSpacing.page)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case .tasks:
            VStack(alignment: .leading, spacing: DeskSpacing.section) {
                taskLayoutControls
                    .padding(.horizontal, DeskSpacing.page)
                TasksView(model: model)
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .triage:
            TriageView(model: model)
        case .analytics:
            AnalyticsReportsView(model: model)
        case .contracts:
            ContractsView(model: model)
        case .companies:
            CompaniesView(model: model)
        case .people:
            PeopleView(model: model)
        case .setup:
            ScrollView {
                VStack(alignment: .leading, spacing: DeskSpacing.section) {
                    SetupView(model: model, updates: updates)
                }
                .padding(DeskSpacing.page)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case .calendar:
            CalendarView(model: model)
        case .mail:
            MailView(model: model)
        case .notes:
            NotesView(model: model)
        case .artifacts:
            ArtifactsSpaceView(model: model)
        }
    }
}
