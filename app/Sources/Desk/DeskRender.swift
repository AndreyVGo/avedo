import AppKit
import DeskCore
import SwiftUI

enum DeskRender {
    @MainActor
    static func writeIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--render-dir"), flag + 1 < arguments.count else { return }
        let directory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let shots: [(name: String, section: DeskCore.Section, layout: DeskCore.TaskLayout?)] = [
            (name: "today", section: .today, layout: nil),
            (name: "board", section: .tasks, layout: .board),
            (name: "matrix", section: .tasks, layout: .matrix),
            (name: "tree", section: .tasks, layout: .tree),
            (name: "analytics", section: .analytics, layout: nil),
            (name: "setup", section: .setup, layout: nil),
            (name: "people", section: .people, layout: nil),
            (name: "companies", section: .companies, layout: nil),
            (name: "contracts", section: .contracts, layout: nil),
        ]
        let appearances: [(suffix: String, name: NSAppearance.Name)] = [
            ("", .aqua),
            ("-dark", .darkAqua),
        ]
        for appearance in appearances {
            for shot in shots {
                let model = DeskModel.sample()
                if shot.section == .people {
                    model.contactsMapFileURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("desk-render-contacts-\(ProcessInfo.processInfo.processIdentifier)-\(appearance.suffix).json")
                    model.use(PreviewContacts())
                }
                model.show(section: shot.section)
                if let layout = shot.layout {
                    model.show(layout: layout)
                }
                write(
                    model,
                    to: directory.appendingPathComponent(shot.name + appearance.suffix + ".png"),
                    appearance: appearance.name
                )
            }
            let search = DeskModel.sample()
            search.use(PreviewChannel())
            search.query = "слово"
            settle(search)
            write(
                search,
                to: directory.appendingPathComponent("search" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
            let mail = DeskModel.sample()
            mail.use(PreviewMail())
            mail.show(section: .mail)
            mail.openLetter(PreviewMail.letterID)
            write(
                mail,
                to: directory.appendingPathComponent("mail" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
            let notes = DeskModel.sample()
            let stamp = ProcessInfo.processInfo.processIdentifier
            let appearanceKey = appearance.suffix.isEmpty ? "light" : appearance.suffix
            notes.notesIndexFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("desk-render-notes-index-\(stamp)-\(appearanceKey).json")
            notes.notesFoldersFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("desk-render-notes-folders-\(stamp).json")
            PreviewNotes.prepareMapping(at: notes.notesFoldersFileURL)
            notes.use(PreviewNotes())
            notes.show(section: .notes)
            notes.loadNotes(force: true)
            notes.bindNoteLink("T-203", link: TaskNoteLink(noteID: PreviewNotes.noteID, title: "Про слово в договоре"))
            notes.openNote(PreviewNotes.noteID)
            settleNotesIndex(notes)
            write(
                notes,
                to: directory.appendingPathComponent("notes" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
            let task = DeskModel.sample()
            task.notesIndexFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("desk-render-task-window-index-\(stamp).json")
            task.notesFoldersFileURL = notes.notesFoldersFileURL
            task.use(PreviewNotes())
            task.show(section: .notes)
            task.loadNotes(force: true)
            settleNotesIndex(task)
            let budgetField = task.addTaskField(title: "Бюджет", kind: .number)
            let stageField = task.addTaskField(title: "Этап", kind: .choice, options: ["Первый", "Второй"])
            let urgentField = task.addTaskField(title: "Срочно", kind: .checkbox)
            if let budgetField { task.setTaskFieldValue("T-203", fieldID: budgetField, value: "120000") }
            if let stageField { task.setTaskFieldValue("T-203", fieldID: stageField, value: "Второй") }
            if let urgentField { task.setTaskFieldValue("T-203", fieldID: urgentField, value: "1") }
            task.bindNoteLink("T-203", link: TaskNoteLink(noteID: PreviewNotes.noteID, title: "Про слово в договоре"))
            task.bindNoteLink("T-203", link: TaskNoteLink(noteID: "preview-note-2", title: "Список вопросов к встрече"))
            let taskArtifacts = preparePreviewArtifacts(for: task)
            for link in taskArtifacts {
                task.bindArtifact(to: "T-203", link: link)
            }
            writeTaskWindow(
                task,
                to: directory.appendingPathComponent("task-window" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
            let contract = DeskModel.sample()
            let contractArtifacts = preparePreviewArtifacts(for: contract)
            if contractArtifacts.count >= 1 {
                contract.bindArtifact(toContract: "contract-D-001", nodeID: nil, link: contractArtifacts[0])
            }
            if contractArtifacts.count >= 2 {
                contract.bindArtifact(toContract: "contract-D-001", nodeID: "contract-D-001-1", link: contractArtifacts[1])
            }
            if let root = contract.contractCard("contract-D-001") {
                writeContractPage(
                    ContractPage(model: contract, node: root),
                    to: directory.appendingPathComponent("contract-page" + appearance.suffix + ".png"),
                    appearance: appearance.name
                )
                writeContractPage(
                    ContractPage(model: contract, node: root, initialArtifactsTarget: "contract-D-001-1"),
                    to: directory.appendingPathComponent("contract-node-page" + appearance.suffix + ".png"),
                    appearance: appearance.name
                )
            }
            let space = DeskModel.sample()
            let spaceArtifacts = preparePreviewArtifacts(for: space)
            if spaceArtifacts.count >= 1 {
                space.bindArtifact(toContract: "contract-D-001", nodeID: nil, link: spaceArtifacts[0])
            }
            if spaceArtifacts.count >= 2 {
                space.bindArtifact(toContract: "contract-D-001", nodeID: "contract-D-001-1", link: spaceArtifacts[1])
            }
            if spaceArtifacts.count >= 3 {
                space.bindArtifact(to: "T-203", link: spaceArtifacts[2])
            }
            if spaceArtifacts.count >= 4 {
                space.bindArtifact(toContract: "contract-D-001", nodeID: "contract-D-001-work1", link: spaceArtifacts[3])
            }
            space.show(section: .artifacts)
            write(
                space,
                to: directory.appendingPathComponent("artifacts" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
            let entity = DeskModel.sample()
            entity.notesIndexFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("desk-render-notes-entity-index-\(stamp).json")
            entity.notesFoldersFileURL = notes.notesFoldersFileURL
            entity.use(PreviewNotes())
            entity.show(section: .notes)
            writeNotesEntity(
                entity,
                to: directory.appendingPathComponent("notes-entity" + appearance.suffix + ".png"),
                appearance: appearance.name
            )
        }
        exit(EXIT_SUCCESS)
    }

    @MainActor
    private static func settle(_ model: DeskModel) {
        let deadline = Date().addingTimeInterval(1)
        while model.channelHits.count < 2, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    @MainActor
    private static func settleNotesIndex(_ model: DeskModel) {
        let deadline = Date().addingTimeInterval(1)
        while model.notesIndexRunning, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    @MainActor
    private static func writeTaskWindow(_ model: DeskModel, to url: URL, appearance: NSAppearance.Name) {
        let view = TaskWindowView(model: model, cardID: "T-203")
            .frame(width: 600, height: 1700)
            .background(Color(nsColor: .windowBackgroundColor))
        writeHosted(view, size: NSSize(width: 600, height: 1700), to: url, appearance: appearance)
    }

    @MainActor
    private static func writeContractPage(_ view: ContractPage, to url: URL, appearance: NSAppearance.Name) {
        writeHosted(
            view.frame(width: 680, height: 1180).background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 680, height: 1180),
            to: url,
            appearance: appearance
        )
    }

    /// Временные файлы и папка только для рендера предпросмотра; в реестр модели
    /// попадает одна пропавшая запись (файл удаляется после добавления).
    @MainActor
    private static func preparePreviewArtifacts(for model: DeskModel) -> [ArtifactLink] {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-render-artifacts-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pdf = dir.appendingPathComponent("Договор D-001.pdf")
        let sheet = dir.appendingPathComponent("Смета.xlsx")
        let folder = dir.appendingPathComponent("Сканы")
        let gone = dir.appendingPathComponent("Пропавший скан.pdf")
        try? Data("%PDF-1.4\n".utf8).write(to: pdf)
        try? Data("preview".utf8).write(to: sheet)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("%PDF-1.4\n".utf8).write(to: gone)
        let links = model.addArtifacts(urls: [pdf, sheet, folder, gone])
        try? FileManager.default.removeItem(at: gone)
        return links
    }

    @MainActor
    private static func writeHosted(_ view: some View, size: NSSize, to url: URL, appearance: NSAppearance.Name) {
        let saved = NSApp.appearance
        let resolved = NSAppearance(named: appearance)
        NSApp.appearance = resolved
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = resolved
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.appearance = resolved
        window.contentView = host
        window.setFrame(NSRect(x: -4000, y: -4000, width: size.width, height: size.height), display: true)
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: url)
            }
        }
        NSApp.appearance = saved
        window.orderOut(nil)
    }

    @MainActor
    private static func writeNotesEntity(_ model: DeskModel, to url: URL, appearance: NSAppearance.Name) {
        let view = NotesView(model: model, initialNodeID: "contract:contract-D-001")
            .frame(width: 590, height: 760)
            .background(Color(nsColor: .windowBackgroundColor))
        let saved = NSApp.appearance
        let resolved = NSAppearance(named: appearance)
        NSApp.appearance = resolved
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 590, height: 760)
        host.appearance = resolved
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.appearance = resolved
        window.contentView = host
        window.setFrame(NSRect(x: -4000, y: -4000, width: 590, height: 760), display: true)
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: url)
            }
        }
        NSApp.appearance = saved
        window.orderOut(nil)
    }

    @MainActor
    private static func write(_ model: DeskModel, to url: URL, appearance: NSAppearance.Name) {
        let saved = NSApp.appearance
        let resolved = NSAppearance(named: appearance)
        NSApp.appearance = resolved
        let host = NSHostingView(rootView: RootView(model: model).frame(width: 1280, height: 800))
        host.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        host.appearance = resolved
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.appearance = resolved
        window.contentView = host
        window.setFrame(NSRect(x: -4000, y: -4000, width: 1280, height: 800), display: true)
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            NSApp.appearance = saved
            window.orderOut(nil)
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        NSApp.appearance = saved
        window.orderOut(nil)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
        return
    }
}

private final class PreviewChannel: ChannelStoring, @unchecked Sendable {
    func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit] {
        _ = (query, embedding)
        return [
            ChannelHit(id: "D-1", kind: .mail, date: "2026-12-03", title: "Про слово", excerpt: "фрагмент"),
            ChannelHit(id: "D-2", kind: .teams, date: "2026-12-03", title: "Разговор", excerpt: "реплика"),
        ]
    }

    func read(identifier: String) async throws -> ChannelText {
        ChannelText(id: identifier, title: "Текст", text: "Текст документа")
    }
}


@MainActor
private final class PreviewMail: MailStoring {
    static let inbox = MailIdentity.mailbox(account: "iCloud", name: "INBOX")
    static let archive = MailIdentity.mailbox(account: "iCloud", name: "Archive")
    static let letterID = MailIdentity.letter(mailboxID: inbox, messageID: "101")

    private let boxes = [
        DeskMailbox(id: MailIdentity.mailbox(account: "Example", name: "Входящие"), account: "Example", name: "Входящие", inbox: true, unread: 3),
        DeskMailbox(id: MailIdentity.mailbox(account: "iCloud", name: "INBOX"), account: "iCloud", name: "INBOX", inbox: true, unread: 1),
        DeskMailbox(id: MailIdentity.mailbox(account: "iCloud", name: "Archive"), account: "iCloud", name: "Archive", inbox: false, unread: 0),
        DeskMailbox(id: MailIdentity.mailbox(account: "Google", name: "INBOX"), account: "Google", name: "INBOX", inbox: true, unread: 0),
    ]

    private let letters = [
        DeskLetter(id: MailIdentity.letter(mailboxID: inbox, messageID: "101"), mailboxID: inbox, messageID: "101", subject: "Про слово в договоре", sender: "ivan.petrov@example.com", received: Date(timeIntervalSince1970: 1_765_900_000), read: false, flagged: true),
        DeskLetter(id: MailIdentity.letter(mailboxID: inbox, messageID: "102"), mailboxID: inbox, messageID: "102", subject: "Сверка отчёта за ноябрь", sender: "elena.smirnova@example.com", received: Date(timeIntervalSince1970: 1_765_800_000), read: true, flagged: false),
        DeskLetter(id: MailIdentity.letter(mailboxID: inbox, messageID: "103"), mailboxID: inbox, messageID: "103", subject: "Re: Отчёт", sender: "office@client.example", received: Date(timeIntervalSince1970: 1_765_700_000), read: true, flagged: false),
    ]

    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void) {
        let chosen = mailboxID ?? PreviewMail.inbox
        update(.picture(MailPicture(mailboxes: boxes, letters: letters.filter { $0.mailboxID == chosen }, mailboxID: chosen)))
    }

    func letter(_ id: String, update: @escaping @MainActor (DeskLetterBody?) -> Void) {
        guard let item = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        update(DeskLetterBody(
            letter: item,
            body: "Добрый день!\n\nОтправляю сводку по задаче. Проверьте, пожалуйста, формулировку и сроки.\n\nС уважением,\nИван",
            attachments: [DeskAttachment(id: "a1", name: "Сводка-ноябрь.pdf", mime: "application/pdf", size: 248_000, downloaded: true)]
        ))
    }

    func reply(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func replyAll(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func forward(_ id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func compose(update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func write(_ outgoing: DeskOutgoing, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func send(id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func signatures(update: @escaping @MainActor ([DeskSignature]) -> Void) { update([]) }
}

@MainActor
private final class PreviewNotes: NotesStoring {
    static let rootID = "preview-root"
    static let companiesGroupID = "preview-companies"
    static let companyFolderID = "preview-company-customer"
    static let contractsGroupID = "preview-contracts-group"
    static let contractFolderID = "preview-contract-D-001"
    static let amendmentGroupID = "preview-amendments"
    static let amendmentFolderID = "preview-amendment-1"
    static let appendixGroupID = "preview-appendices"
    static let appendixFolderID = "preview-appendix-1"
    static let epicGroupID = "preview-epics"
    static let epicFolderID = "preview-epic-1"
    static let workGroupID = "preview-works"
    static let workFolderID = "preview-work-1"
    static let projectsGroupID = "preview-projects"
    static let projectFolderID = "preview-project-desk"
    static let projectEpicFolderID = "preview-project-epic-PRJ-80"
    static let personalFolderID = "preview-folder"
    static let noteID = "preview-note"

    private let folders = [
        DeskNoteFolder(id: rootID, account: "iCloud", name: "Avedo"),
        DeskNoteFolder(id: companiesGroupID, account: "iCloud", name: "Заказчики и контрагенты", parentID: rootID),
        DeskNoteFolder(id: companyFolderID, account: "iCloud", name: "АО «Заказчик»", parentID: companiesGroupID),
        DeskNoteFolder(id: contractsGroupID, account: "iCloud", name: "Договоры", parentID: companyFolderID),
        DeskNoteFolder(id: contractFolderID, account: "iCloud", name: "Договор D-001", parentID: contractsGroupID),
        DeskNoteFolder(id: amendmentGroupID, account: "iCloud", name: "Доп. соглашения", parentID: contractFolderID),
        DeskNoteFolder(id: amendmentFolderID, account: "iCloud", name: "Доп. соглашение № 1", parentID: amendmentGroupID),
        DeskNoteFolder(id: appendixGroupID, account: "iCloud", name: "Приложения", parentID: contractFolderID),
        DeskNoteFolder(id: appendixFolderID, account: "iCloud", name: "Приложение № 1", parentID: appendixGroupID),
        DeskNoteFolder(id: epicGroupID, account: "iCloud", name: "Эпики", parentID: contractFolderID),
        DeskNoteFolder(id: epicFolderID, account: "iCloud", name: "Проект: пилот", parentID: epicGroupID),
        DeskNoteFolder(id: workGroupID, account: "iCloud", name: "Работы", parentID: contractFolderID),
        DeskNoteFolder(id: workFolderID, account: "iCloud", name: "Настройка рассылки уведомлений", parentID: workGroupID),
        DeskNoteFolder(id: projectsGroupID, account: "iCloud", name: "Проекты", parentID: rootID),
        DeskNoteFolder(id: projectFolderID, account: "iCloud", name: "desk", parentID: projectsGroupID),
        DeskNoteFolder(id: projectEpicFolderID, account: "iCloud", name: "Задачи: понятные уровни, управление и сортировка", parentID: projectFolderID),
        DeskNoteFolder(id: personalFolderID, account: "iCloud", name: "Личные заметки"),
    ]

    private let notes = [
        DeskNoteSummary(id: noteID, folderID: contractFolderID, account: "iCloud", folderName: "Договор D-001", title: "Про слово в договоре", created: 1_765_800_000, modified: 1_765_900_000),
        DeskNoteSummary(id: "preview-note-2", folderID: companyFolderID, account: "iCloud", folderName: "АО «Заказчик»", title: "Список вопросов к встрече", created: 1_765_700_000, modified: 1_765_800_000),
        DeskNoteSummary(id: "preview-note-3", folderID: amendmentFolderID, account: "iCloud", folderName: "Доп. соглашение № 1", title: "Правки к доп. соглашению", created: 1_765_600_000, modified: 1_765_700_000),
        DeskNoteSummary(id: "preview-note-4", folderID: personalFolderID, account: "iCloud", folderName: "Личные заметки", title: "Личная заметка", created: 1_765_500_000, modified: 1_765_600_000),
        DeskNoteSummary(id: "preview-note-5", folderID: rootID, account: "iCloud", folderName: "Avedo", title: "Заметка в корне", created: 1_765_400_000, modified: 1_765_500_000),
    ]

    static func prepareMapping(at url: URL?) {
        guard let url else { return }
        var map = NotesFolderMap(root: NotesFolderRoot(account: "iCloud", folderID: rootID, name: "Avedo"))
        let entries: [NotesFolderEntry] = [
            NotesFolderEntry(entityKind: NotesWikiEntityKind.company, entityID: "company-customer", folderID: companyFolderID, name: "АО «Заказчик»", account: "iCloud", parentID: companiesGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.contract, entityID: "contract-D-001", folderID: contractFolderID, name: "Договор D-001", account: "iCloud", parentID: contractsGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.contractNode, entityID: "contract-D-001-1", folderID: amendmentFolderID, name: "Доп. соглашение № 1", account: "iCloud", parentID: amendmentGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.contractNode, entityID: "contract-D-001-app1", folderID: appendixFolderID, name: "Приложение № 1", account: "iCloud", parentID: appendixGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.contractNode, entityID: "contract-D-001-epic1", folderID: epicFolderID, name: "Проект: пилот", account: "iCloud", parentID: epicGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.contractNode, entityID: "contract-D-001-work1", folderID: workFolderID, name: "Настройка рассылки уведомлений", account: "iCloud", parentID: workGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.treeNode, entityID: "desk", folderID: projectFolderID, name: "desk", account: "iCloud", parentID: projectsGroupID),
            NotesFolderEntry(entityKind: NotesWikiEntityKind.treeNode, entityID: "PRJ-80", folderID: projectEpicFolderID, name: "Задачи: понятные уровни, управление и сортировка", account: "iCloud", parentID: projectFolderID),
        ]
        for entry in entries {
            map.upsert(entry)
        }
        map.save(to: url)
    }

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (DeskNoteBody?) -> Void) {
        guard let note = notes.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        let attachmentItems: [DeskNoteAttachment]
        if note.id == Self.noteID {
            attachmentItems = [
                DeskNoteAttachment(
                    id: "preview-att-1",
                    name: "Договор D-001.pdf",
                    contentIdentifier: "preview-cid-contract",
                    contentType: "application/pdf"
                ),
                DeskNoteAttachment(
                    id: "preview-att-2",
                    name: "",
                    contentIdentifier: "preview-cid-scan"
                ),
            ]
        } else {
            attachmentItems = []
        }
        update(DeskNoteBody(
            id: note.id,
            title: note.title,
            plaintext: "Не использовать слово «гарантия» в описании этапа.\n\nВместо него — «сроки и ответственность».",
            html: "<p>Не использовать слово «гарантия» в описании этапа.</p>",
            attachments: attachmentItems.count,
            summary: note,
            attachmentItems: attachmentItems
        ))
    }

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        update(DeskNoteSummary(id: "preview-new", folderID: folderID ?? Self.personalFolderID, account: "iCloud", folderName: "Личные заметки", title: title, created: 1_765_900_000, modified: 1_765_900_000))
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(true)
    }

    func indexNotes(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    ) {
        let inFolder = notes.filter { $0.folderID == folderID }.sorted { $0.id < $1.id }
        let slice = Array(inFolder.dropFirst(max(offset, 0)).prefix(max(limit, 1)))
        let items = slice.map { note in
            NotesIndexedNote(
                id: note.id,
                title: note.title,
                modified: note.modified,
                body: "Не использовать слово «гарантия» в описании этапа."
            )
        }
        update(NotesIndexedBatch(total: inFolder.count, notes: items))
    }
}

@MainActor
private final class PreviewContacts: ContactsStoring {
    private var nextContact = 1

    func loadGroup(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (ContactsLoadResult) -> Void
    ) {
        update(.loaded(ContactsGroupSnapshot(groupIdentifier: "preview-group", groupName: name, contacts: [])))
    }

    func create(
        _ contact: DeskContact,
        inGroup groupIdentifier: String,
        update: @escaping @MainActor (DeskContact?, String?) -> Void
    ) {
        var created = contact
        created.identifier = "preview-contact-\(nextContact)"
        nextContact += 1
        update(created, nil)
    }

    func update(_ contact: DeskContact, update: @escaping @MainActor (Bool, String?) -> Void) {
        update(true, nil)
    }

    func remove(
        identifier: String,
        fromGroup groupIdentifier: String,
        update: @escaping @MainActor (Bool, String?) -> Void
    ) {
        update(true, nil)
    }
}
