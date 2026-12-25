import Foundation
import Testing
@testable import DeskCore

struct TestStoreFailure: Error, CustomStringConvertible {
    var description: String { "сломанный файл" }
}

// MARK: - Общие тестовые фикстуры

@MainActor
func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(5)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

func testTempURL(prefix: String, filename: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent(filename)
}

func testInbox() -> DeskMailbox {
    testMailbox(name: "INBOX", inbox: true)
}

func testArchive() -> DeskMailbox {
    testMailbox(name: "Archive", inbox: false)
}

func testMailbox(account: String = "iCloud", name: String, inbox: Bool) -> DeskMailbox {
    DeskMailbox(
        id: MailIdentity.mailbox(account: account, name: name),
        account: account,
        name: name,
        inbox: inbox
    )
}

func testLetter(
    box: DeskMailbox,
    messageID: String,
    subject: String = "Письмо",
    sender: String = "a@b.c",
    read: Bool = false,
    flagged: Bool = false,
    received: TimeInterval? = nil,
    rfcID: String? = nil
) -> DeskLetter {
    testLetter(
        mailboxID: box.id,
        messageID: messageID,
        subject: subject,
        sender: sender,
        read: read,
        flagged: flagged,
        received: received ?? TimeInterval(Int(messageID) ?? 0),
        rfcID: rfcID
    )
}

func testLetter(
    mailboxID: String,
    messageID: String,
    subject: String = "Письмо",
    sender: String = "a@b.c",
    read: Bool = false,
    flagged: Bool = false,
    received: TimeInterval = 100,
    rfcID: String? = nil
) -> DeskLetter {
    DeskLetter(
        id: MailIdentity.letter(mailboxID: mailboxID, messageID: messageID),
        mailboxID: mailboxID,
        messageID: messageID,
        subject: subject,
        sender: sender,
        received: Date(timeIntervalSince1970: received),
        read: read,
        flagged: flagged,
        rfcID: rfcID
    )
}

func testCard(
    _ id: String = "T-1",
    title: String = "Задача",
    column: WorkColumn = .new,
    quadrant: Int = 1,
    who: String? = nil,
    description: String = "",
    branches: [TaskBranch] = [],
    mail: [TaskMail] = [],
    letters: [TaskLetterLink] = [],
    notes: [TaskNoteLink] = [],
    closed: String? = nil
) -> WorkCard {
    WorkCard(
        id: id,
        title: title,
        column: column,
        quadrant: quadrant,
        who: who,
        description: description,
        branches: branches,
        mail: mail,
        letters: letters,
        notes: notes,
        closed: closed
    )
}

func testSnapshot(
    cards: [WorkCard] = [],
    section: Section = .today,
    taskLayout: TaskLayout = .board,
    cardID: String? = nil,
    people: [Person] = [],
    companies: [Company] = [],
    contracts: [ContractNode] = []
) -> DeskSnapshot {
    var snapshot = DeskSnapshot.empty
    snapshot.cards = cards
    snapshot.settings.place = Place(section: section, taskLayout: taskLayout, cardID: cardID)
    snapshot.people = people
    snapshot.companies = companies
    snapshot.contracts = contracts
    return snapshot
}

@MainActor
func testModel(
    cards: [WorkCard] = [],
    section: Section = .tasks,
    taskLayout: TaskLayout = .board,
    cardID: String? = nil,
    contracts: [ContractNode] = []
) -> (model: DeskModel, store: TestDeskStore) {
    let snapshot = testSnapshot(
        cards: cards,
        section: section,
        taskLayout: taskLayout,
        cardID: cardID,
        contracts: contracts
    )
    let store = TestDeskStore(snapshot)
    return (DeskModel(snapshot: snapshot, store: store), store)
}

final class TestDeskStore: DeskStoring {
    var snapshot: DeskSnapshot
    private(set) var saves = 0
    private(set) var settingsSaves = 0
    private(set) var analyticsSaves = 0
    var analyticsFile: AnalyticsFile = .empty
    private let failing: Bool
    var agentWorkingDirectory: String? = nil

    var fullSaves: Int { saves - settingsSaves }

    init(_ snapshot: DeskSnapshot = .sample(), failing: Bool = false) {
        self.snapshot = snapshot
        self.failing = failing
    }

    func load() throws -> DeskSnapshot {
        if failing { throw TestStoreFailure() }
        return snapshot
    }

    func save(_ snapshot: DeskSnapshot) throws {
        if failing { throw TestStoreFailure() }
        saves += 1
        self.snapshot = snapshot
    }

    func saveSettings(_ settings: DeskSettings) throws {
        if failing { throw TestStoreFailure() }
        saves += 1
        settingsSaves += 1
        snapshot.settings = settings
    }

    func loadAnalytics() -> AnalyticsFile {
        analyticsFile
    }

    func saveAnalytics(_ file: AnalyticsFile) throws {
        if failing { throw TestStoreFailure() }
        analyticsSaves += 1
        analyticsFile = file
    }
}

@MainActor
struct AgentProbe {
    let root: URL
    let script: URL
    let commandID = "probe"

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-agent-probe-\(UUID().uuidString)", isDirectory: true)
        script = root.appendingPathComponent("probe")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = """
        #!/bin/zsh
        print -n x >> "${0:A}.marker"
        print -l -- "$@" > "${0:A}.args"
        while IFS= read -r line; do
          print -r -- "$line" >> "${0:A}.inbox"
        done
        """
        try Data(source.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    static func snapshot() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-203", title: "Карточка для пробы", column: .back, quadrant: 1, who: "Иван"),
        ]
        snapshot.tree = [
            TreeNode(id: "desk", kind: .project, name: "Проект", children: [
                TreeNode(id: "N-1", kind: .task, name: "Задача"),
            ]),
        ]
        snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "T-203")
        return snapshot
    }

    func command(arguments: [String] = []) -> AgentCommand {
        AgentCommand(id: commandID, title: "probe", executable: script.path, arguments: arguments)
    }

    func model(arguments: [String]) -> DeskModel {
        var snapshot = Self.snapshot()
        snapshot.settings.commands = [command(arguments: arguments)]
        return DeskModel(snapshot: snapshot, store: nil)
    }

    func markerText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".marker"), encoding: .utf8)
    }

    func argsText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".args"), encoding: .utf8)
    }

    func inboxText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".inbox"), encoding: .utf8)
    }

    func waitMarker() async throws -> String {
        let found = await waitUntil { markerText() != nil }
        #expect(found)
        return markerText() ?? ""
    }

    func waitArgs() async throws -> String {
        let found = await waitUntil { argsText() != nil }
        #expect(found)
        return argsText() ?? ""
    }

    func waitInbox(containing needle: String? = nil) async throws -> String {
        let found = await waitUntil {
            guard let text = inboxText(), !text.isEmpty else { return false }
            guard let needle else { return true }
            return text.contains(needle)
        }
        #expect(found)
        return inboxText() ?? ""
    }

    func waitUntil(_ body: () -> Bool) async -> Bool {
        await Self.waitUntil(body)
    }

    static func waitUntil(_ body: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if body() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return body()
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
