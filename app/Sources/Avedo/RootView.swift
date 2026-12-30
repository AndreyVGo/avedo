import AppKit
import AvedoCore
import UserNotifications
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AvedoModel
    @ObservedObject var updates: AvedoUpdater
    @Environment(\.openWindow) private var openWindow
    @AvedoState private var sidebarCollapsed = false
    @AvedoState private var drawerUserChoice: Bool?
    @AvedoState private var showIntro = false
    @AppStorage("avedo.intro.seen") private var introSeen = false
    @AppStorage("avedo.sidebar.width") private var sidebarWidth = 248.0
    @AppStorage("avedo.drawer.width") private var drawerWidth = 360.0
    @AvedoState private var sidebarDragStart: Double?
    @AvedoState private var drawerDragStart: Double?
    @AvedoState private var settingsCategory: SetupView.SetupCategory = .general
    @State private var drawerReady = false

    var body: some View {
        GeometryReader { geometry in
            let drawerHidden = model.place.section == .setup || (drawerUserChoice ?? (geometry.size.width < 1400))
            let minSidebar: CGFloat = 190
            let maxSidebar: CGFloat = 380
            let minDrawer: CGFloat = 280
            let maxDrawer: CGFloat = 520
            let sidebarLimit = max(
                minSidebar,
                geometry.size.width - (drawerHidden ? 0 : min(max(CGFloat(drawerWidth), minDrawer), maxDrawer)) - 400
            )
            let sidebar = min(max(CGFloat(sidebarWidth), minSidebar), min(maxSidebar, sidebarLimit))
            let drawerLimit = max(minDrawer, geometry.size.width - (sidebarCollapsed ? 0 : sidebar) - 400)
            let drawer = min(max(CGFloat(drawerWidth), minDrawer), min(maxDrawer, drawerLimit))
            VStack(spacing: 0) {
                panel(drawerHidden: drawerHidden)
                Divider()
                HStack(spacing: 0) {
                    if !sidebarCollapsed {
                        SidebarView(model: model)
                            .frame(width: sidebar, alignment: .topLeading)
                        PanelResizer(
                            identifier: "sidebar-resize",
                            onDrag: { translation in
                                resizeSidebar(
                                    translation: translation,
                                    windowWidth: geometry.size.width,
                                    drawerHidden: drawerHidden,
                                    drawer: drawer
                                )
                            },
                            onEnd: { sidebarDragStart = nil },
                            onReset: { sidebarWidth = 248 }
                        )
                    }
                    sectionBody
                    if !drawerHidden {
                        if drawerReady {
                            PanelResizer(
                                identifier: "drawer-resize",
                                onDrag: { translation in
                                    resizeDrawer(
                                        translation: translation,
                                        windowWidth: geometry.size.width,
                                        sidebar: sidebar
                                    )
                                },
                                onEnd: { drawerDragStart = nil },
                                onReset: { drawerWidth = 360 }
                            )
                            DrawerView(model: model)
                                .frame(width: drawer)
                        } else {
                            // Ширина инспектора резервируется сразу, содержимое
                            // достраивается следующим проходом после первого кадра.
                            Color.clear
                                .frame(width: drawer)
                        }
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
            if !drawerReady {
                DispatchQueue.main.async { drawerReady = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .avedoShowIntro)) { _ in
            showIntro = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .avedoOpenSettingsSections)) { _ in
            settingsCategory = .sections
            model.show(section: .setup)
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

    private func resizeSidebar(
        translation: CGFloat,
        windowWidth: CGFloat,
        drawerHidden: Bool,
        drawer: CGFloat
    ) {
        if sidebarDragStart == nil { sidebarDragStart = sidebarWidth }
        let start = sidebarDragStart ?? sidebarWidth
        let maxByWindow = max(190, windowWidth - (drawerHidden ? 0 : drawer) - 400)
        let limit = min(380, maxByWindow)
        sidebarWidth = Double(min(max(start + Double(translation), 190), Double(limit)))
    }

    private func resizeDrawer(
        translation: CGFloat,
        windowWidth: CGFloat,
        sidebar: CGFloat
    ) {
        if drawerDragStart == nil { drawerDragStart = drawerWidth }
        let start = drawerDragStart ?? drawerWidth
        let maxByWindow = max(280, windowWidth - sidebar - 400)
        let limit = min(520, maxByWindow)
        drawerWidth = Double(min(max(start - Double(translation), 280), Double(limit)))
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
                    if model.place.section != .setup {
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
                    }
                    Spacer(minLength: 8)
                    UpdateHeaderControl(updates: updates)
                }
                searchButton
            }
        }
        .padding(.horizontal, AvedoSpacing.page)
        .padding(.vertical, AvedoSpacing.row)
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

    private var sectionBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.place.section != .setup {
                sectionHeader
            }
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onAppear { AvedoPerf.mark("section.detail \(model.place.section.rawValue)") }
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
                    Text(verbatim: AvedoDateText.longDateTitle())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("section-date")
                } else if section == .tasks {
                    Text(verbatim: String(
                        format: deskLocalized("%d открытых"),
                        model.cards.filter { $0.column != .done }.count
                    ))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("section-count")
                } else if section == .triage {
                    let count = model.triageCount
                    Text(verbatim: count == 0
                        ? deskLocalized("Всё разобрано")
                        : String(format: deskLocalized("%d в очереди"), count))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("section-count")
                } else if section == .mail {
                    let unread = model.mailStatus.unread
                    let text = unread == 0
                        ? deskLocalized("Нет непрочитанных")
                        : (unread == 1
                            ? deskLocalized("1 непрочитанное")
                            : String(format: deskLocalized("%d непрочитанных"), unread))
                    Text(verbatim: text)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("section-count")
                } else if section == .calendar {
                    Text(verbatim: WindowCounts.eventsPhrase(count))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("section-count")
                } else if section != .analytics && section != .setup {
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
        .padding(.horizontal, AvedoSpacing.page)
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
                .padding(AvedoSpacing.page)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .onAppear { AvedoPerf.mark("section.appear today") }
        case .tasks:
            TasksView(model: model)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onAppear { AvedoPerf.mark("section.appear tasks") }
        case .triage:
            TriageView(model: model)
                .onAppear { AvedoPerf.mark("section.appear triage") }
        case .analytics:
            AnalyticsReportsView(model: model)
                .onAppear { AvedoPerf.mark("section.appear analytics") }
        case .contracts:
            ContractsView(model: model)
                .onAppear { AvedoPerf.mark("section.appear contracts") }
        case .companies:
            CompaniesView(model: model)
                .onAppear { AvedoPerf.mark("section.appear companies") }
        case .people:
            PeopleView(model: model)
                .onAppear { AvedoPerf.mark("section.appear people") }
        case .setup:
            SetupView(model: model, updates: updates, category: $settingsCategory)
                .onAppear { AvedoPerf.mark("section.appear setup") }
        case .calendar:
            CalendarView(model: model)
                .onAppear { AvedoPerf.mark("section.appear calendar") }
        case .mail:
            MailView(model: model)
                .onAppear { AvedoPerf.mark("section.appear mail") }
        case .notes:
            NotesView(model: model)
                .onAppear { AvedoPerf.mark("section.appear notes") }
        case .artifacts:
            ArtifactsSpaceView(model: model)
                .onAppear { AvedoPerf.mark("section.appear artifacts") }
        }
    }
}
