import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct StoreWriteFailureTests {
    @Test func invalidCardIDLeavesThePreviousSnapshotUntouchedAndRetryWorks() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        var first = AvedoSnapshot.empty
        first.cards = [
            WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1),
            WorkCard(id: "A-2", title: "Вторая", column: .new, quadrant: 2),
        ]
        first.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос", options: ["Да"]),
        ]
        try store.save(first)
        let before = try folderContents(folder)
        let loadedBefore = try FileAvedoStore(directory: folder).load()

        var broken = first
        broken.cards = [
            WorkCard(id: "A-1", title: "Изменённая", column: .work, quadrant: 1),
            WorkCard(id: "1bad", title: "Плохой id", column: .new, quadrant: 1),
        ]
        broken.decisions = []
        broken.settings.place.section = .setup
        let error = try #require(try deskError { try store.save(broken) })
        #expect(error.description.contains("1bad"))
        #expect(error.description.contains("id не годится"))
        #expect(try folderContents(folder) == before)
        #expect(try FileAvedoStore(directory: folder).load() == loadedBefore)

        var fixed = broken
        fixed.cards[1] = WorkCard(id: "A-3", title: "Третья", column: .new, quadrant: 1)
        try store.save(fixed)
        let loadedAfter = try FileAvedoStore(directory: folder).load()
        #expect(loadedAfter == fixed)
        #expect(loadedAfter.cards.map(\.id) == ["A-1", "A-3"])
        #expect(loadedAfter.decisions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/A-2.md").path))
    }

    @Test func duplicateIDsAreRejectedBeforeAnythingIsWritten() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        var first = AvedoSnapshot.empty
        first.cards = [WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1)]
        first.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос", options: ["Да"]),
        ]
        try store.save(first)
        let before = try folderContents(folder)

        var repeatedCards = first
        repeatedCards.cards = [
            WorkCard(id: "A-2", title: "Раз", column: .new, quadrant: 1),
            WorkCard(id: "A-2", title: "Два", column: .new, quadrant: 1),
        ]
        let cardError = try #require(try deskError { try store.save(repeatedCards) })
        #expect(cardError.description == "tasks: повтор A-2")
        #expect(try folderContents(folder) == before)

        var repeatedDecisions = first
        repeatedDecisions.decisions = [
            Decision(id: "D-2", group: .manage, kind: "Ответить", title: "Раз", options: ["Да"]),
            Decision(id: "D-2", group: .manage, kind: "Ответить", title: "Два", options: ["Да"]),
        ]
        let decisionError = try #require(try deskError { try store.save(repeatedDecisions) })
        #expect(decisionError.description == "decisions: повтор D-2")
        #expect(try folderContents(folder) == before)
        #expect(try store.load() == first)
    }

    @Test func unwritableTasksFolderKeepsOldFilesAndRetrySucceeds() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tasks = folder.appendingPathComponent("tasks")
        let store = FileAvedoStore(directory: folder)
        var first = AvedoSnapshot.empty
        first.cards = [WorkCard(id: "A-1", title: "Старая", column: .new, quadrant: 1)]
        try store.save(first)
        let before = try folderContents(folder)
        let loadedBefore = try store.load()

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tasks.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tasks.path) }

        var second = first
        second.cards[0].title = "Новая"
        let error = try #require(try deskError { try store.save(second) })
        #expect(error.description == "не записан A-1.md")
        #expect(try folderContents(folder) == before)
        #expect(try FileAvedoStore(directory: folder).load() == loadedBefore)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tasks.path)
        try store.save(second)
        #expect(try store.load() == second)
    }

    @Test func failedWriteIsNotCachedAndRetryWritesTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        var first = AvedoSnapshot.empty
        first.cards = [WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1)]
        try store.save(first)

        // Каталог-заглушка на месте нового файла: атомарная запись в него не удаётся.
        let settingsBefore = try Data(contentsOf: folder.appendingPathComponent("settings.json"))
        let stub = folder.appendingPathComponent("tasks/B-1.md", isDirectory: true)
        try FileManager.default.createDirectory(at: stub, withIntermediateDirectories: true)
        var second = first
        second.cards.append(WorkCard(id: "B-1", title: "Вторая", column: .new, quadrant: 2))
        let error = try #require(try deskError { try store.save(second) })
        #expect(error.description == "не записан B-1.md")
        #expect(try Data(contentsOf: folder.appendingPathComponent("settings.json")) == settingsBefore)
        #expect(try String(contentsOf: folder.appendingPathComponent("tasks/A-1.md"), encoding: .utf8)
            == "---\nid: A-1\norder: 0\ncolumn: new\nquadrant: 1\n---\n\nПервая\n")

        try FileManager.default.removeItem(at: stub)
        try store.save(second)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/B-1.md").path))
        #expect(try FileAvedoStore(directory: folder).load() == second)
    }

    @Test func storePathThatIsAFileIsReportedAsAvedoDataError() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("not-a-folder")
        try Data("занято".utf8).write(to: file)
        let store = FileAvedoStore(directory: file)
        let saveError = try #require(try deskError { try store.save(.empty) })
        #expect(saveError.description == "не создана папка tasks")
        let loadError = try #require(try deskError { try store.load() })
        #expect(loadError.description.hasPrefix("нет файла settings.json"))
        #expect(try String(contentsOf: file, encoding: .utf8) == "занято")
    }

    @Test func failedStaleRemovalKeepsFilesAndReportsTheError() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tasks = folder.appendingPathComponent("tasks")
        let store = FileAvedoStore(directory: folder)
        var first = AvedoSnapshot.empty
        first.cards = [WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1)]
        try store.save(first)
        let before = try folderContents(folder)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tasks.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tasks.path) }

        let empty = AvedoSnapshot.empty
        let error = try #require(try deskError { try store.save(empty) })
        #expect(error.description == "не удалён A-1.md")
        #expect(try folderContents(folder) == before)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tasks.path)
        try store.save(empty)
        #expect(try store.load().cards.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: tasks.appendingPathComponent("A-1.md").path))
    }

    @Test func minimalSettingsReadWithDefaultsAndSaveWritesOnlyKnownFields() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tasks"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("decisions"), withIntermediateDirectories: true)
        try Data(emptyRates.utf8).write(to: folder.appendingPathComponent("rates.json"))
        try Data(#"{"nodes":[]}"#.utf8).write(to: folder.appendingPathComponent("tree.json"))
        let minimal = """
        {"expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"board"}
        """
        try Data(minimal.utf8).write(to: folder.appendingPathComponent("settings.json"))

        let store = FileAvedoStore(directory: folder)
        let loaded = try store.load()
        #expect(loaded.settings.place.cardID == nil)
        #expect(loaded.settings.place.section == .tasks)
        #expect(loaded.settings.place.taskLayout == .board)
        #expect(loaded.settings.commands.isEmpty)
        #expect(loaded.settings.embedding.isDefault)
        #expect(loaded.settings.expanded.isEmpty)
        #expect(loaded.settings.mailAccountOrder.isEmpty)
        #expect(loaded.settings.mailMailboxOrder.isEmpty)
        #expect(loaded.settings.mailCollapsedAccounts.isEmpty)
        #expect(loaded.settings.mailFavoriteMailboxes.isEmpty)
        #expect(loaded.settings.mailBlockedSenders.isEmpty)
        #expect(loaded.settings.showClosed == false)
        #expect(loaded.settings.showManage == true)
        #expect(loaded.settings.showProject == true)

        try store.save(loaded)
        let settingsURL = folder.appendingPathComponent("settings.json")
        let rawSettings = try String(contentsOf: settingsURL, encoding: .utf8)
        let expectedSettings = """
        {
          "commands" : [

          ],
          "expanded" : [

          ],
          "section" : "tasks",
          "showClosed" : false,
          "showManage" : true,
          "showProject" : true,
          "taskLayout" : "board"
        }

        """
        #expect(rawSettings == expectedSettings)
        let object = try jsonObject(settingsURL)
        #expect(Set(object.keys) == [
            "commands", "expanded", "section", "showClosed", "showManage",
            "showProject", "taskLayout",
        ])
        #expect(object["selectedCommand"] == nil)
        #expect(object["apiKey"] == nil)
        #expect(try Set(jsonObject(folder.appendingPathComponent("rates.json")).keys) == ["client", "hours", "internal"])
        #expect(try Set(jsonObject(folder.appendingPathComponent("tree.json")).keys) == ["nodes"])
        #expect(try store.load() == loaded)
        let top = try Set(FileManager.default.contentsOfDirectory(atPath: folder.path))
        #expect(top == ["decisions", "tasks", "settings.json", "rates.json", "tree.json", "people.json", "companies.json", "contracts.json"])
    }

    @Test func incompleteSettingsFileIsRejectedByContract() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let settingsURL = folder.appendingPathComponent("settings.json")

        try Data("""
        {"cardID":"T-1","commands":[],"expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true}
        """.utf8).write(to: settingsURL)
        var error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "settings.json: поля не сходятся")

        try Data("""
        {"cardID":"T-1","expanded":[],"section":"nowhere","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"board"}
        """.utf8).write(to: settingsURL)
        error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "settings.json: неизвестный раздел nowhere")

        try Data("""
        {"cardID":"T-1","expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"grid"}
        """.utf8).write(to: settingsURL)
        error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "settings.json: неизвестный вид grid")

        try Data("""
        {"cardID":"1bad","expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"board"}
        """.utf8).write(to: settingsURL)
        error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "settings.json: id не годится для имени файла")

        try Data("""
        {"embeddingProvider":"fastembed","expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"board"}
        """.utf8).write(to: settingsURL)
        error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "settings.json: неизвестная модель эмбеддингов fastembed")
    }

    @Test func brokenJSONFilesReportTheirName() throws {
        let missing: [(String, String)] = [
            ("settings.json", "нет файла settings.json"),
            ("tree.json", "нет файла tree.json"),
        ]
        for (name, message) in missing {
            let folder = try makeFolder("missing-\(name)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try writeAvedo(to: folder)
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            let error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
            #expect(error.description == message)
        }

        let corrupt: [(String, String)] = [
            ("settings.json", "settings.json: поля не сходятся"),
            ("tree.json", "tree.json: поля не сходятся"),
            ("people.json", "people.json: поля не сходятся"),
            ("companies.json", "companies.json: поля не сходятся"),
            ("contracts.json", "contracts.json: поля не сходятся"),
        ]
        for (name, message) in corrupt {
            let folder = try makeFolder("broken-\(name)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try writeAvedo(to: folder)
            if ["people.json", "companies.json", "contracts.json"].contains(name) {
                try Data("[]".utf8).write(to: folder.appendingPathComponent(name))
            }
            try Data("{".utf8).write(to: folder.appendingPathComponent(name))
            let error = try #require(try deskError { try FileAvedoStore(directory: folder).load() })
            #expect(error.description == message)
        }
    }

    @Test func markdownFieldErrorsAndDuplicatePeopleAreNamed() throws {
        let unknown = try makeFolder("unknown")
        defer { try? FileManager.default.removeItem(at: unknown) }
        try writeAvedo(to: unknown, header: "priority: 1\n")
        var error = try #require(try deskError { try FileAvedoStore(directory: unknown).load() })
        #expect(error.description == "T-9.md: неизвестное поле priority")

        let order = try makeFolder("order")
        defer { try? FileManager.default.removeItem(at: order) }
        try writeAvedo(to: order)
        let taskURL = order.appendingPathComponent("tasks/T-9.md")
        let taskText = try String(contentsOf: taskURL, encoding: .utf8)
            .replacingOccurrences(of: "order: 0", with: "order: 1.5")
        try Data(taskText.utf8).write(to: taskURL)
        error = try #require(try deskError { try FileAvedoStore(directory: order).load() })
        #expect(error.description == "T-9.md: нет целого order")

        let duplicate = try makeFolder("duplicate")
        defer { try? FileManager.default.removeItem(at: duplicate) }
        try writeAvedo(to: duplicate)
        try Data("""
        [{"id":"p1","name":"А","kind":"employee"},{"id":"p1","name":"Б","kind":"employee"}]
        """.utf8).write(to: duplicate.appendingPathComponent("people.json"))
        error = try #require(try deskError { try FileAvedoStore(directory: duplicate).load() })
        #expect(error.description == "people.json: повтор p1")
    }

    private func deskError(_ body: () throws -> Void) -> AvedoDataError? {
        do {
            try body()
            return nil
        } catch {
            return error as? AvedoDataError
        }
    }

    private func folderContents(_ folder: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else {
            return result
        }
        for case let url as URL in enumerator {
            let relative = String(url.path.dropFirst(folder.path.count))
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isDirectory == true {
                result[relative + "/"] = Data()
            } else if values.isRegularFile == true {
                result[relative] = try Data(contentsOf: url)
            }
        }
        return result
    }

    private func jsonObject(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}
