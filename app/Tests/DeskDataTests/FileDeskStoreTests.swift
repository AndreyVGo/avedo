import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct FileDeskStoreTests {
    @Test func sampleRoundTripsThroughJsonAndMarkdown() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileDeskStore(directory: folder).save(.sample())
        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded == .sample())
        let task = try String(contentsOf: folder.appendingPathComponent("tasks/T-203.md"), encoding: .utf8)
        let decision = try String(contentsOf: folder.appendingPathComponent("decisions/PRJ-109.md"), encoding: .utf8)
        #expect(task.contains("column: back"))
        #expect(task.contains("Настройка рассылки уведомлений"))
        #expect(decision.contains("Историю задачи хранить"))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("rates.json").path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("tree.json").path))
    }

    @Test func contractsLegacyCompanyMigratesToParticipantsAndStaysReadable() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.empty
        snapshot.companies = [Company(id: "c1", name: "Первая", kind: .customer)]
        snapshot.contracts = [
            ContractNode(id: "k1", kind: .contract, title: "Проект", participants: [
                ProjectParticipant(kind: .company, entityID: "c1", role: .vendor),
            ])
        ]
        let store = FileDeskStore(directory: folder)
        try store.save(snapshot)
        let saved = try Data(contentsOf: folder.appendingPathComponent("contracts.json"))
        let savedJSON = try #require(try JSONSerialization.jsonObject(with: saved) as? [[String: Any]])
        let savedNode = try #require(savedJSON.first)
        #expect(savedNode["companyID"] == nil)
        #expect((savedNode["participants"] as? [[String: Any]])?.first?["role"] as? String == "vendor")

        let legacy = #"[{"id":"k1","kind":"contract","title":"Старый проект","companyID":"c1","children":[]}]"#
        try Data(legacy.utf8).write(to: folder.appendingPathComponent("contracts.json"))
        let loaded = try store.load()
        #expect(loaded.contracts.first?.companyID == "c1")
        #expect(loaded.contracts.first?.participants == [
            ProjectParticipant(kind: .company, entityID: "c1", role: .customer)
        ])
        try store.save(loaded)
        let reopened = try store.load()
        #expect(reopened.contracts.first?.participants == [
            ProjectParticipant(kind: .company, entityID: "c1", role: .customer)
        ])
    }

    @Test func secondSaveLeavesUntouchedFilesInPlace() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1),
            WorkCard(id: "A-2", title: "Нетронутая", column: .new, quadrant: 2),
        ]
        let store = FileDeskStore(directory: folder)
        try store.save(snapshot)
        let kept = folder.appendingPathComponent("tasks/A-2.md")
        let edited = folder.appendingPathComponent("tasks/A-1.md")
        let keptNumber = try fileNumber(kept)
        let editedNumber = try fileNumber(edited)
        snapshot.cards[0].title = "Другое название"
        try store.save(snapshot)
        #expect(try fileNumber(kept) == keptNumber)
        #expect(try fileNumber(edited) != editedNumber)
        let loaded = try store.load()
        #expect(loaded.cards.first { $0.id == "A-1" }?.title == "Другое название")
        #expect(loaded.cards.first { $0.id == "A-2" }?.title == "Нетронутая")
    }

    @Test func firstSaveAfterLoadLeavesUntouchedFilesInPlace() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "A-1", title: "Первая", column: .new, quadrant: 1),
            WorkCard(id: "A-2", title: "Нетронутая", column: .new, quadrant: 2),
        ]
        try FileDeskStore(directory: folder).save(snapshot)
        let kept = folder.appendingPathComponent("tasks/A-2.md")
        let keptNumber = try fileNumber(kept)
        let reopened = FileDeskStore(directory: folder)
        let loaded = try reopened.load()
        try reopened.save(loaded)
        #expect(try fileNumber(kept) == keptNumber)
    }

    @Test func staleTaskFilesAreRemovedButForeignMarkdownStays() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileDeskStore(directory: folder)
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [WorkCard(id: "A-1", title: "Временная", column: .new, quadrant: 1)]
        try store.save(snapshot)
        let notes = folder.appendingPathComponent("tasks/notes.md")
        try Data("# Заметка".utf8).write(to: notes)
        let other = folder.appendingPathComponent("tasks/other.md")
        try Data("---\nid: someone-else\norder: 0\n---\n\nТекст".utf8).write(to: other)

        snapshot.cards = []
        try store.save(snapshot)

        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/A-1.md").path))
        #expect(FileManager.default.fileExists(atPath: notes.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
    }

    @Test func emptyRatesStayUncalculatedAfterRestart() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileDeskStore(directory: folder).save(.sample())
        let before = try String(contentsOf: folder.appendingPathComponent("rates.json"), encoding: .utf8)
        let hasDigit = before.contains { $0.isNumber }
        #expect(!hasDigit)

        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
        model.hoursDraft = "8"
        model.clientDraft = ""
        model.applyMoney()

        let again = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(again.hours == "8")
        #expect(again.hoursLine.value == "8 ч")
        #expect(again.costLine.value == Money.notCalculated)
        #expect(again.marginLine.value == Money.notCalculated)
        let after = try String(contentsOf: folder.appendingPathComponent("rates.json"), encoding: .utf8)
        #expect(after.contains("8"))
        #expect(!after.contains("0"))
        #expect(!after.contains("₽"))
    }

    @Test func moveAndAnswerLandInMarkdown() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileDeskStore(directory: folder)
        try store.save(.sample())
        let model = DeskModel.opening(store: store)
        model.move("T-203", to: .work)
        model.answer("PRJ-109", "С релиза 1")
        model.show(section: .setup)

        let task = try String(contentsOf: folder.appendingPathComponent("tasks/T-203.md"), encoding: .utf8)
        let decision = try String(contentsOf: folder.appendingPathComponent("decisions/PRJ-109.md"), encoding: .utf8)
        let settings = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(task.contains("column: work"))
        #expect(decision.contains("answer: \"С релиза 1\""))
        #expect(settings.contains("\"section\" : \"setup\""))

        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.cards.first { $0.id == "T-203" }?.column == .work)
        #expect(loaded.answers["PRJ-109"] == "С релиза 1")
        #expect(loaded.settings.place.section == .setup)
    }

    @Test func handWrittenFilesDoNotTurnEmptyMoneyIntoZero() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeHandDesk(to: folder, rates: """
        {"hours":"","client":"","internal":""}
        """)
        let loaded = try FileDeskStore(directory: folder).load()
        let model = DeskModel(snapshot: loaded, store: nil)
        #expect(model.card("T-1")?.title == "Проверка файла")
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func aNoteUnderTheTitleSurvivesTheNextSave() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeHandDesk(to: folder, rates: """
        {"hours":"","client":"","internal":""}
        """)
        let taskURL = folder.appendingPathComponent("tasks/T-1.md")
        var text = try String(contentsOf: taskURL, encoding: .utf8)
        text += "\nЗаметка владельца не должна пропасть.\n"
        try Data(text.utf8).write(to: taskURL)
        let store = FileDeskStore(directory: folder)
        let loaded = try store.load()
        try store.save(loaded)
        let saved = try String(contentsOf: taskURL, encoding: .utf8)
        #expect(saved.contains("Проверка файла"))
        #expect(saved.contains("Заметка владельца не должна пропасть."))
        #expect(loaded.cards.first?.title == "Проверка файла")
    }

    @Test func numericZeroInRatesIsRejected() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeHandDesk(to: folder, rates: """
        {"hours":0,"client":"","internal":""}
        """)
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.storageNote?.contains("не прочитаны") == true)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/T-203.md").path))
    }

    @Test func resolveFindsTheDataFolderOrTheArgument() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = folder.appendingPathComponent("data")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: data.appendingPathComponent("settings.json"))
        let executable = folder
            .appendingPathComponent("app/.build/Avedo.app/Contents/MacOS/Avedo")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: executable)

        let found = FileDeskStore.resolve(arguments: [], executable: executable)
        #expect(folderPath(found) == folderPath(data))

        let forced = folder.appendingPathComponent("elsewhere", isDirectory: true)
        let chosen = FileDeskStore.resolve(arguments: ["--store", forced.path], executable: executable)
        #expect(folderPath(chosen) == folderPath(forced))
    }

    @Test func outsideBinaryDoesNotWriteTheSampleAndAPointerReadsATempFolder() throws {
        let sandbox = try makeFolder()
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let defaultStore = try makeFolder("default-store")
        defer { try? FileManager.default.removeItem(at: defaultStore) }
        var executable = sandbox.appendingPathComponent("outside", isDirectory: true)
        for name in ["a", "b", "c", "d", "e", "f", "g", "h", "i"] {
            executable.appendPathComponent(name, isDirectory: true)
        }
        executable.appendPathComponent("Avedo.app/Contents/MacOS/Avedo")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not-a-real-binary".utf8).write(to: executable)
        let pointer = sandbox.appendingPathComponent("store-path")

        let missing = FileDeskStore.resolve(
            arguments: [],
            executable: executable,
            pointer: pointer,
            defaultStore: defaultStore
        )
        #expect(folderPath(missing) == folderPath(defaultStore))
        let model = DeskModel.missingStore()
        model.show(section: .setup)
        model.move("T-203", to: .work)
        let before = try FileManager.default.subpathsOfDirectory(atPath: sandbox.path)
        #expect(model.storageNote?.contains("Папка файлов стола не найдена") == true)
        #expect(model.card("T-203") != nil)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
        #expect(!before.contains { $0.hasSuffix(".md") || $0.hasSuffix(".json") })

        try Data("\n".utf8).write(to: pointer)
        let blankPointer = FileDeskStore.resolve(
            arguments: [],
            executable: executable,
            pointer: pointer,
            defaultStore: defaultStore
        )
        #expect(folderPath(blankPointer) == folderPath(defaultStore))
        let emptyFolder = sandbox.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyFolder, withIntermediateDirectories: true)
        try Data(emptyFolder.path.utf8).write(to: pointer)
        let invalidPointer = FileDeskStore.resolve(
            arguments: [],
            executable: executable,
            pointer: pointer,
            defaultStore: defaultStore
        )
        #expect(folderPath(invalidPointer) == folderPath(defaultStore))

        let data = sandbox.appendingPathComponent("known-data", isDirectory: true)
        try writeHandDesk(to: data, rates: """
        {"hours":"","client":"","internal":""}
        """)
        try Data((data.path + "\n").utf8).write(to: pointer)
        let found = FileDeskStore.resolve(arguments: [], executable: executable, pointer: pointer)
        #expect(folderPath(found) == folderPath(data))
        let opened = DeskModel.opening(store: FileDeskStore(directory: try #require(found)))
        #expect(opened.card("T-1")?.title == "Проверка файла")
        #expect(opened.card("T-203") == nil)
        #expect(opened.storageNote == nil)
        #expect(opened.hoursLine.value == Money.notCalculated)
        #expect(opened.costLine.value == Money.notCalculated)
        #expect(opened.marginLine.value == Money.notCalculated)

        let other = sandbox.appendingPathComponent("other-store", isDirectory: true)
        let forced = FileDeskStore.resolve(
            arguments: ["--store", other.path],
            executable: executable,
            pointer: pointer
        )
        #expect(folderPath(forced) == folderPath(other))
        let walked = FileDeskStore.resolve(arguments: [], executable: executable, pointer: pointer)
        #expect(folderPath(walked) == folderPath(data))
    }

    @Test func commandsRoundTripAndOldSettingsStayEmpty() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.sample()
        snapshot.settings.commands = [
            AgentCommand(id: "echo", title: "echo", executable: "/bin/echo", arguments: ["-n"]),
            AgentCommand(id: "true", title: "true", executable: "/usr/bin/true", arguments: []),
        ]
        try FileDeskStore(directory: folder).save(snapshot)
        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.settings.commands == snapshot.settings.commands)
        let text = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(!text.contains("selectedCommand"))

        try writeHandDesk(to: folder, rates: """
        {"hours":"","client":"","internal":""}
        """)
        let old = try FileDeskStore(directory: folder).load()
        #expect(old.settings.commands.isEmpty)
        let model = DeskModel(snapshot: old, store: nil)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)

        let kept = """
        {"cardID":"T-1","commands":[{"arguments":["-n"],"executable":"/bin/echo","id":"echo","title":"echo"},{"arguments":["exec"],"executable":"/usr/bin/true","id":"codex","title":"codex"}],"expanded":["desk"],"section":"tasks","selectedCommand":"echo","showClosed":true,"showManage":true,"showMoney":false,"showProject":true,"taskLayout":"matrix"}
        """
        try Data(kept.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let opened = try FileDeskStore(directory: folder).load()
        #expect(opened.settings.commands.map(\.id) == ["echo", "codex"])
        #expect(opened.settings.commands.first?.arguments == ["-n"])
        #expect(opened.settings.place.cardID == "T-1")
        #expect(opened.settings.place.section == .tasks)
        #expect(opened.settings.place.taskLayout == .matrix)
        #expect(opened.settings.showClosed == true)
        #expect(opened.settings.showMoney == false)
        #expect(opened.settings.expanded == ["desk"])
        let editor = DeskModel(snapshot: opened, store: FileDeskStore(directory: folder))
        editor.editingCommandID = "echo"
        editor.setCommandArguments("-n\n-e\n")
        let again = try FileDeskStore(directory: folder).load()
        let rewritten = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(!rewritten.contains("selectedCommand"))
        #expect(again.settings.commands.first { $0.id == "echo" }?.arguments == ["-n", "-e"])
        #expect(again.settings.commands.first { $0.id == "codex" }?.arguments == ["exec"])
        #expect(again.settings.place.cardID == "T-1")
        #expect(again.settings.place.section == .tasks)
        #expect(again.settings.place.taskLayout == .matrix)
        #expect(again.settings.showClosed == true)
        #expect(again.settings.showMoney == false)
        #expect(again.settings.expanded == ["desk"])
    }

    @Test func sessionDoesNotRewriteTaskFiles() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("print-args")
        let source = """
        #!/bin/zsh
        print -n x >> "${0:A}.marker"
        while IFS= read -r line; do
          print -r -- "$line" >> "${0:A}.inbox"
        done
        """
        try Data(source.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        var snapshot = DeskSnapshot.sample()
        snapshot.settings.commands = [
            AgentCommand(id: "probe", title: "probe", executable: script.path, arguments: []),
        ]
        try FileDeskStore(directory: folder).save(snapshot)
        let written = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(!written.contains("selectedCommand"))
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        defer { model.stopAgent() }
        let marker = URL(fileURLWithPath: script.path + ".marker")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        model.show(section: .tasks)
        let taskBefore = try Data(contentsOf: folder.appendingPathComponent("tasks/T-203.md"))
        let decisionBefore = try Data(contentsOf: folder.appendingPathComponent("decisions/PRJ-109.md"))
        model.askAgent()
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        model.beginAgent("probe")
        let inbox = try await waitForFile(URL(fileURLWithPath: script.path + ".inbox"))
        let taskAfter = try Data(contentsOf: folder.appendingPathComponent("tasks/T-203.md"))
        let decisionAfter = try Data(contentsOf: folder.appendingPathComponent("decisions/PRJ-109.md"))
        #expect(taskAfter == taskBefore)
        #expect(decisionAfter == decisionBefore)
        #expect(inbox.contains("\"place\":\"task\""))
        #expect(model.agentSession?.isRunning == true)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(try String(contentsOf: marker, encoding: .utf8) == "x")
    }

    @Test func settingsOnDiskRoundTripWhateverPlaceAndCommandAreWritten() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeHandDesk(to: folder, rates: """
        {"hours":"","client":"","internal":""}
        """)
        let fixture = """
        {"cardID":"P-7","commands":[{"arguments":["--model","ds"],"executable":"/opt/bin/agent","id":"agent","oneShotFlags":["--model"],"title":"agent"}],"expanded":["A-1"],"section":"mail","selectedCommand":"agent","showClosed":false,"showManage":false,"showMoney":false,"showProject":false,"taskLayout":"tree"}
        """
        try Data(fixture.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let store = FileDeskStore(directory: folder)
        let loaded = try store.load()
        #expect(loaded.settings.place.section == .mail)
        #expect(loaded.settings.place.cardID == "P-7")
        #expect(loaded.settings.place.taskLayout.rawValue == "tree")
        #expect(loaded.settings.showClosed == false)
        #expect(loaded.settings.showManage == false)
        #expect(loaded.settings.showMoney == false)
        #expect(loaded.settings.showProject == false)
        #expect(loaded.settings.expanded == ["A-1"])
        #expect(loaded.settings.commands.map(\.id) == ["agent"])
        #expect(loaded.settings.commands.map(\.executable) == ["/opt/bin/agent"])
        #expect(loaded.settings.commands.map(\.arguments) == [["--model", "ds"]])
        #expect(loaded.settings.commands.map(\.oneShotFlags) == [["--model"]])

        try store.save(loaded)
        let writtenAfter = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(!writtenAfter.contains("selectedCommand"))
        let again = try store.load()
        #expect(again.settings.place.section == .mail)
        #expect(again.settings.place.cardID == "P-7")
        #expect(again.settings.place.taskLayout.rawValue == "tree")
        #expect(again.settings.commands.map(\.id) == ["agent"])
        #expect(again.settings.commands.map(\.executable) == ["/opt/bin/agent"])
        #expect(again.settings.commands.map(\.arguments) == [["--model", "ds"]])
        #expect(again.settings.commands.map(\.oneShotFlags) == [["--model"]])

        let model = DeskModel(snapshot: loaded, store: nil)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func embeddingChoiceRoundTripsAndABadValueIsLeftAlone() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileDeskStore(directory: folder)
        try store.save(.sample())
        let model = DeskModel.opening(store: store)
        model.show(section: .setup)
        let untouched = try settingsObject(folder)
        #expect(untouched["embeddingProvider"] == nil)
        #expect(untouched["embeddingModel"] == nil)
        #expect(untouched["apiKey"] == nil)
        let loadedDefault = try FileDeskStore(directory: folder).load()
        #expect(loadedDefault.settings.embedding.isDefault)
        #expect(loadedDefault.settings.place.section == .setup)

        model.embeddingProvider = .ollama
        model.embeddingName = "nomic-embed-text"
        let written = try settingsObject(folder)
        #expect(written["embeddingProvider"] as? String == "ollama")
        #expect(written["embeddingModel"] as? String == "nomic-embed-text")
        #expect(written["apiKey"] == nil)
        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.settings.embedding.provider == .ollama)
        #expect(loaded.settings.embedding.name == "nomic-embed-text")
        #expect(loaded.settings.commands == loadedDefault.settings.commands)
        #expect(loaded.settings.place.cardID == loadedDefault.settings.place.cardID)

        model.embeddingName = ""
        model.embeddingProvider = .api
        let cleared = try settingsObject(folder)
        #expect(cleared["embeddingProvider"] == nil)
        #expect(cleared["embeddingModel"] == nil)

        try writeHandDesk(to: folder, rates: """
        {"hours":"","client":"","internal":""}
        """)
        let settingsURL = folder.appendingPathComponent("settings.json")
        let original = try String(contentsOf: settingsURL, encoding: .utf8)
        let broken = original.replacingOccurrences(
            of: "{",
            with: "{\"embeddingProvider\":\"fastembed\","
        )
        try Data(broken.utf8).write(to: settingsURL)
        let before = try Data(contentsOf: settingsURL)
        #expect(throws: DeskDataError.self) {
            _ = try FileDeskStore(directory: folder).load()
        }
        let opened = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(opened.cards.isEmpty)
        #expect(opened.storageNote?.contains("не прочитаны") == true)
        #expect(opened.hoursLine.value == Money.notCalculated)
        #expect(opened.costLine.value == Money.notCalculated)
        #expect(opened.marginLine.value == Money.notCalculated)
        let after = try Data(contentsOf: settingsURL)
        #expect(after == before)
    }

    @Test func partialRatesDoNotInventASum() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeHandDesk(to: folder, rates: """
        {"hours":"8","client":"","internal":"1000"}
        """)
        let loaded = try FileDeskStore(directory: folder).load()
        let model = DeskModel(snapshot: loaded, store: nil)
        #expect(model.hoursLine.value == "8 ч")
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func channelSearchSeparatesMailAndTeamsAndReadsOnlyFound() async throws {
        let stub = ChannelRunnerStub { args in
            if args.first == "show" {
                return .finished(AgentRunResult(
                    stdout: "/tmp/letter.md\n\nТекст письма про слово\n",
                    stderr: "",
                    code: 0
                ))
            }
            if args.contains("сломать") {
                return .finished(AgentRunResult(stdout: "", stderr: "", code: 2))
            }
            let kind = args.contains("--kind") ? args[args.firstIndex(of: "--kind")! + 1] : "mail"
            return .finished(AgentRunResult(stdout: kind == "teams" ? Self.teamsJSON : Self.mailJSON, stderr: "", code: 0))
        }
        let store = CommandChannelStore(executable: "/opt/tools/channel", runner: stub)
        let choice = EmbeddingChoice(provider: .ollama, name: "nomic-embed-text")

        let hits = try await store.search(query: "слово", embedding: choice)
        #expect(hits.map(\.id) == (1 ... 10).map { "M\($0)" } + ["C1", "C2"])
        #expect(hits.prefix(10).allSatisfy { $0.kind == .mail })
        #expect(hits.suffix(2).map(\.kind) == [.teams, .teams])
        #expect(hits.allSatisfy { !$0.excerpt.contains("скрытый") && $0.title != "заметка" })

        let page = try await store.read(identifier: "M1")
        #expect(page.title == "Письмо 1")
        #expect(page.text.contains("Текст письма про слово"))
        #expect(!page.text.contains("letter.md"))

        await #expect(throws: ChannelFailure.self) {
            try await store.read(identifier: "M11")
        }
        await #expect(throws: ChannelFailure.self) {
            try await store.search(query: "сломать", embedding: choice)
        }

        let calls = stub.calls
        #expect(calls[0] == ["search", "--json", "--kind", "mail", "--limit", "10", "слово"])
        #expect(calls[1] == ["search", "--json", "--kind", "teams", "--limit", "10", "слово"])
        #expect(calls[2] == ["show", "M1"])
        #expect(!calls.contains(["show", "M11"]))
        #expect(calls.last == ["search", "--json", "--kind", "mail", "--limit", "10", "сломать"])
        #expect(calls.allSatisfy { ["search", "show"].contains($0.first ?? "") })
        let flat = calls.flatMap { $0 }
        #expect(!flat.contains("nomic-embed-text"))
    }

    @Test func showReadsADocumentOutsideTheLastSearchList() async throws {
        let stub = ChannelRunnerStub { args in
            if args.first == "show" {
                return .finished(AgentRunResult(
                    stdout: "/tmp/letter.md\n\nТекст письма про слово\n",
                    stderr: "",
                    code: 0
                ))
            }
            return .finished(AgentRunResult(stdout: Self.singleMailJSON, stderr: "", code: 0))
        }
        let store = CommandChannelStore(executable: "/opt/tools/channel", runner: stub)
        _ = try await store.search(query: "слово", embedding: EmbeddingChoice(provider: .api, name: ""))
        await #expect(throws: ChannelFailure.self) {
            try await store.read(identifier: "M11")
        }
        let page = try await store.show(identifier: "M11")
        #expect(page.id == "M11")
        #expect(page.text.contains("Текст письма про слово"))
        #expect(stub.calls.contains(["show", "M11"]))
        #expect(!stub.calls.contains(["show", "M11", "M11"]))
    }

    private static let mailJSON = """
    {"hits":[\( (1 ... 12).map { "{\"id\":\"M\($0)\",\"kind\":\"mail\",\"date\":\"2026-12-01\",\"title\":\"Письмо \($0)\",\"snippet\":\"фрагмент\",\"text\":\"скрытый текст\"}" }.joined(separator: ",") ),{"id":" ","kind":"mail","title":"пусто"},{"id":"N1","kind":"note","title":"заметка"}]}
    """

    private static let teamsJSON = """
    {"hits":[{"id":"C1","kind":"teams","date":"2026-12-02","title":"Чат 1","snippet":"фрагмент чата"},{"id":"C2","kind":"teams","date":"2026-12-03","title":"Чат 2","snippet":"ещё"}]}
    """

    private static let singleMailJSON = """
    {"hits":[{"id":"M1","kind":"mail","date":"2026-12-01","title":"Письмо 1","snippet":"фрагмент"}]}
    """

    @Test func hiddenSectionsAndAvatarsRoundTripThroughFiles() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.empty
        snapshot.settings.hiddenSections = [.tasks, .mail]
        snapshot.people = [Person(id: "P-1", name: "Человек", kind: .personal, avatar: "person-P-1.png")]
        snapshot.companies = [Company(id: "C-1", name: "Компания", kind: .customer, avatar: "company-C-1.png")]
        let store = FileDeskStore(directory: folder)
        try store.save(snapshot)
        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.settings.hiddenSections == [.tasks, .mail])
        #expect(loaded.people.first?.avatar == "person-P-1.png")
        #expect(loaded.companies.first?.avatar == "company-C-1.png")
    }

    @Test func customTaskFieldsRoundTripThroughFiles() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = DeskSnapshot.empty
        let definitions = [
            TaskFieldDefinition(id: "F-1", title: "Бюджет", kind: .number),
            TaskFieldDefinition(id: "F-2", title: "Этап", kind: .choice, options: ["Первый", "Второй"]),
            TaskFieldDefinition(id: "F-3", title: "Комментарий", kind: .text),
            TaskFieldDefinition(id: "F-4", title: "Ссылка", kind: .link),
        ]
        snapshot.settings.taskFields = definitions
        let values = [
            "F-1": "120000",
            "F-2": "Второй",
            "F-3": "смета \"Альфа\" \\\\ 2",
            "F-4": "https://example.com/page",
        ]
        snapshot.cards = [
            WorkCard(
                id: "T-1",
                title: "Задача",
                column: .work,
                quadrant: 2,
                customFields: values
            ),
        ]
        snapshot.cards.append(WorkCard(id: "T-2", title: "Без значений", column: .new, quadrant: 4))
        let store = FileDeskStore(directory: folder)
        try store.save(snapshot)
        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.settings.taskFields == definitions)
        #expect(loaded.cards.first?.customFields == values)
        #expect(loaded.cards.last?.customFields.isEmpty == true)
        let text = try String(contentsOf: folder.appendingPathComponent("tasks/T-1.md"), encoding: .utf8)
        #expect(text.contains("customFields:"))
    }

    private func settingsObject(_ folder: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: folder.appendingPathComponent("settings.json"))
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func folderPath(_ url: URL?) -> String? {
        guard let path = url?.standardizedFileURL.path else { return nil }
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private func waitForFile(_ url: URL) async throws -> String {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                return text
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        #expect(!text.isEmpty)
        return text
    }
}

private final class ChannelRunnerStub: AgentRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []
    private let answer: @Sendable ([String]) -> AgentRunOutcome

    init(answer: @escaping @Sendable ([String]) -> AgentRunOutcome) {
        self.answer = answer
    }

    var calls: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func run(executable: String, arguments: [String], workingDirectory: String?) async -> AgentRunOutcome {
        lock.lock()
        recorded.append(arguments)
        lock.unlock()
        return answer(arguments)
    }

    func open(
        executable: String,
        arguments: [String],
        workingDirectory: String?,
        firstInput: String,
        onOutput: @escaping @MainActor @Sendable (String) -> Void,
        onFinish: @escaping @MainActor @Sendable () -> Void
    ) -> AgentOpenResult {
        .failed("подставной исполнитель")
    }
}
