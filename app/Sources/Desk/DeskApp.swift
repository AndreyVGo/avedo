import AppKit
import DeskCore
import DeskData
import SwiftUI
import UserNotifications

final class DeskNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DeskNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor
final class DeskAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: DeskModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.mailIndexNeedsFlush else { return .terminateNow }
        if model.mailIndexRunning {
            model.stopMailIndexing()
        }
        Task { @MainActor in
            await model.flushMailIndex()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct DeskApp: App {
    @NSApplicationDelegateAdaptor(DeskAppDelegate.self) private var appDelegate
    @StateObject private var model = DeskApp.makeModel()

    @MainActor
    private static func makeModel() -> DeskModel {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        guard let directory = FileDeskStore.resolve(arguments: arguments, executable: executable) else {
            return DeskModel.missingStore(arguments: arguments)
        }
        let model = DeskModel.opening(
            store: FileDeskStore(directory: directory),
            arguments: arguments
        )
        if let root = PersonalMemory.resolve(arguments: arguments) {
            model.use(FolderMemoryStore(root: root))
        }
        if let executable = ChannelExecutable.resolved() {
            model.use(CommandChannelStore(executable: executable))
        }
        model.use(EventKitCalendarStore())
        model.use(EventKitRemindersStore())
        model.use(ContactsStore())
        model.use(MailScriptStore())
        model.use(NotesScriptStore())
        observeRemindersActivation(for: model)
        model.useArtifacts(SpotlightArtifactSearch())
        UNUserNotificationCenter.current().delegate = DeskNotificationDelegate.shared
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
        return model
    }

    /// Возврат в приложение и уход в фон: активация окна запускает
    /// автосинхронизацию «Напоминаний» с троттлингом в модели.
    @MainActor
    private static func observeRemindersActivation(for model: DeskModel) {
        let center = NotificationCenter.default
        center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            Task { @MainActor in
                model?.notifyRemindersAppBecameActive()
                model?.notifyContactsAppBecameActive()
            }
        }
        center.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            Task { @MainActor in
                model?.notifyRemindersAppResignedActive()
                model?.notifyContactsAppResignedActive()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .frame(minWidth: 1100, minHeight: 680)
                .onAppear {
                    appDelegate.model = model
                    DeskRender.writeIfRequested()
                }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Отменить") { model.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!model.canUndo)
                    .help("Вернуть прошлое изменение задач, дерева, людей или расчёта")
            }
            CommandGroup(after: .textEditing) {
                Button("Выделить все") { model.selectAllVisible() }
                    .keyboardShortcut("a", modifiers: .command)
                    .disabled(model.screenSelection.kind == nil && model.mainScreenKind == nil)
                Button("Снять выделение") { model.clearScreenSelection() }
                    .disabled(model.screenSelection.isEmpty)
            }
            CommandMenu("Раздел") {
                Button("Сегодня") { model.show(section: .today) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Задачи") { model.show(section: .tasks) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Проекты") { model.show(section: .contracts) }
                Button("Компании") { model.show(section: .companies) }
                Button("Контакты") { model.show(section: .people) }
                Button("Аналитика") { model.show(section: .analytics) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Настройка") { model.show(section: .setup) }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Календарь") { model.show(section: .calendar) }
                    .keyboardShortcut("5", modifiers: .command)
                Button("Почта") { model.show(section: .mail) }
                    .keyboardShortcut("6", modifiers: .command)
                Button("Заметки") { model.show(section: .notes) }
                    .keyboardShortcut("8", modifiers: .command)
                Divider()
                Button("Депо") { model.show(layout: .tree) }
                .keyboardShortcut("7", modifiers: .command)
                Button("Доска") { model.show(layout: .board) }
                Button("Матрица") { model.show(layout: .matrix) }
            }
        }
        WindowGroup(id: "task", for: String.self) { $cardID in
            TaskWindowHost(model: model, cardID: $cardID)
        }
        .defaultSize(width: 640, height: 560)
    }
}
