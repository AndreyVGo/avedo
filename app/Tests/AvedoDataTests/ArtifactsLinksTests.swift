import AvedoCore
import AvedoData
import Foundation
import Testing

private let artifactID1 = "6F1C2E0A-8B0D-4F1E-9A4D-2C7E5B6D8A90"
private let artifactID2 = "0B7C2E0A-8B0D-4F1E-9A4D-2C7E5B6D8A91"

@MainActor
struct ArtifactsLinksTests {
    private func deskError(_ body: () throws -> Void) -> AvedoDataError? {
        do {
            try body()
            return nil
        } catch {
            return error as? AvedoDataError
        }
    }

    private func standardPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    // MARK: - Задачи: чтение и запись artifacts:

    @Test func taskArtifactsRoundTripKeepsLegacyFieldsAndOmitsPaths() throws {
        let folder = try makeFolder("artifacts-task")
        defer { try? FileManager.default.removeItem(at: folder) }
        let link1 = ArtifactLink(id: artifactID1, title: "Договор D-010.pdf")
        let link2 = ArtifactLink(id: artifactID2, title: "Отчёт (март) / «итог»")
        let link3 = ArtifactLink(id: UUID().uuidString, title: "")
        let mail = TaskMail(id: "D-4", title: "Договор")
        let letter = TaskLetterLink(rfcID: "A@B", subject: "Тема письма")
        let note = TaskNoteLink(noteID: "note-1", title: "Заметка")
        let branch = TaskBranch(kind: .customer, name: "Ромашка")
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(
                id: "T-1",
                title: "Задача со ссылками",
                column: .work,
                quadrant: 2,
                who: "Иван",
                comments: 2,
                description: "Описание задачи",
                branches: [branch],
                mail: [mail],
                letters: [letter],
                notes: [note],
                artifacts: [link1, link2, link3]
            ),
        ]
        let store = FileAvedoStore(directory: folder)
        try store.save(snapshot)

        let file = folder.appendingPathComponent("tasks/T-1.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("artifacts:\n"))
        #expect(text.contains("  - \"\(artifactID1) Договор D-010.pdf\"\n"))
        #expect(text.contains("  - \"\(artifactID2) Отчёт (март) / «итог»\"\n"))
        #expect(text.contains("  - \(link3.id)\n"))
        #expect(text.contains("mail:\n  - \"D-4 Договор\"\n"))
        #expect(text.contains("letters:\n"))
        #expect(text.contains("notes:\n"))
        #expect(!text.contains("bookmark"))
        #expect(!text.contains("\"path\""))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards == snapshot.cards)
        let card = try #require(loaded.cards.first)
        #expect(card.artifacts == [link1, link2, link3])
        #expect(card.mail == [mail])
        #expect(card.letters == [letter])
        #expect(card.notes == [note])
        #expect(card.branches == [branch])
        #expect(card.title == "Задача со ссылками")
        #expect(card.description == "Описание задачи")

        let before = try Data(contentsOf: file)
        try FileAvedoStore(directory: folder).save(loaded)
        let after = try Data(contentsOf: file)
        #expect(before == after)
    }

    @Test func taskArtifactsSkipBadLinesAndKeepFirstDuplicate() throws {
        let folder = try makeFolder("artifacts-task-lines")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "artifacts:\n"
                + "  - \"\(artifactID1) Отчёт за март\"\n"
                + "  - \"%D0%B0%D1%80%D1%82-1 Кириллический id\"\n"
                + "  - \"not-a-uuid Мусор\"\n"
                + "  - \"\(artifactID2) Второй\"\n"
                + "  - \"\(artifactID1) Дубль\"\n"
                + "  - \"\"\n"
                + "  - \"\(artifactID2)\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        let card = try #require(loaded.cards.first)
        #expect(card.artifacts == [
            ArtifactLink(id: artifactID1, title: "Отчёт за март"),
            ArtifactLink(id: artifactID2, title: "Второй"),
        ])
    }

    @Test func taskArtifactKeyPercentEncodingRoundTripsSpecialID() {
        let link = ArtifactLink(id: "артефакт 1|%20/файл", title: "Отчёт")
        #expect(link.key.unicodeScalars.allSatisfy { $0.isASCII })
        #expect(!link.key.contains(" "))
        #expect(!link.key.contains("|"))
        #expect(ArtifactLink(key: link.key, title: link.title) == link)
    }

    @Test func taskScalarArtifactsFieldRejectsFile() throws {
        let folder = try makeFolder("artifacts-task-scalar")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "artifacts: \"\(artifactID1) Договор\"\n")
        let error = try #require(deskError { _ = try FileAvedoStore(directory: folder).load() })
        #expect(error.description.contains("ссылки на артефакты должны быть списком"))
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("ссылки на артефакты должны быть списком") == true)
    }

    @Test func oldTaskWithoutArtifactsReadsEmptyAndDoesNotWriteField() throws {
        let folder = try makeFolder("artifacts-task-old")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let loaded = try FileAvedoStore(directory: folder).load()
        let card = try #require(loaded.cards.first)
        #expect(card.artifacts.isEmpty)
        try FileAvedoStore(directory: folder).save(loaded)
        let text = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        #expect(!text.contains("artifacts:"))
    }

    // MARK: - Договоры и узлы: artifacts в contracts.json

    @Test func contractAndNodeArtifactsRoundTripThroughJSON() throws {
        let folder = try makeFolder("artifacts-contracts")
        defer { try? FileManager.default.removeItem(at: folder) }
        let rootLink = ArtifactLink(id: artifactID1, title: "Договор D-010.pdf")
        let childLink = ArtifactLink(id: artifactID2, title: "Доп. соглашение № 1.docx")
        let root = ContractNode(
            id: "c-1",
            kind: .contract,
            title: "Договор D-010",
            companyID: "co-1",
            artifacts: [rootLink],
            children: [
                ContractNode(id: "c-2", kind: .amendment, title: "Доп. соглашение № 1", artifacts: [childLink]),
                ContractNode(id: "c-3", kind: .appendix, title: "Приложение № 1"),
            ]
        )
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [Company(id: "co-1", name: "Ромашка", kind: .customer)]
        snapshot.contracts = [root]
        let store = FileAvedoStore(directory: folder)
        try store.save(snapshot)

        let url = folder.appendingPathComponent("contracts.json")
        let data = try Data(contentsOf: url)
        let raw = String(decoding: data, as: UTF8.self)
        #expect(raw.contains("\"artifacts\""))
        #expect(!raw.contains("bookmark"))
        #expect(!raw.contains("\"path\""))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let rootJSON = try #require(json.first)
        let rootArts = try #require(rootJSON["artifacts"] as? [[String: Any]])
        #expect(rootArts.count == 1)
        #expect(Set(rootArts[0].keys) == ["id", "title"])
        #expect(rootArts[0]["id"] as? String == artifactID1)
        #expect(rootArts[0]["title"] as? String == "Договор D-010.pdf")
        let children = try #require(rootJSON["children"] as? [[String: Any]])
        let firstChild = try #require(children.first)
        let childArts = try #require(firstChild["artifacts"] as? [[String: Any]])
        #expect(childArts.count == 1)
        #expect(childArts[0]["id"] as? String == artifactID2)
        #expect(children.count == 2)
        #expect(children[1]["artifacts"] == nil)

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.contracts == snapshot.contracts)
        #expect(loaded.contracts[0].artifacts == [rootLink])
        #expect(loaded.contracts[0].children[0].artifacts == [childLink])
        #expect(loaded.contracts[0].children[1].artifacts.isEmpty)
        #expect(loaded.contracts[0].id == "c-1")
        #expect(loaded.contracts[0].kind == .contract)
        #expect(loaded.contracts[0].companyID == "co-1")
        #expect(loaded.contracts[0].children.map(\.id) == ["c-2", "c-3"])

        let before = try Data(contentsOf: url)
        try FileAvedoStore(directory: folder).save(loaded)
        let after = try Data(contentsOf: url)
        #expect(before == after)
    }

    @Test func oldContractsWithoutArtifactsReadEmptyAndWriteNoField() throws {
        let folder = try makeFolder("artifacts-contracts-old")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.empty)
        let old = #"[{"id":"c-1","kind":"contract","title":"Договор","children":[{"id":"c-2","kind":"amendment","title":"Доп","children":[]}]}]"#
        let url = folder.appendingPathComponent("contracts.json")
        try Data(old.utf8).write(to: url)
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.contracts.count == 1)
        #expect(loaded.contracts[0].artifacts.isEmpty)
        #expect(loaded.contracts[0].children[0].artifacts.isEmpty)
        try FileAvedoStore(directory: folder).save(loaded)
        let saved = try String(contentsOf: url, encoding: .utf8)
        #expect(!saved.contains("\"artifacts\""))
        #expect(saved.contains("c-1"))
        #expect(saved.contains("c-2"))
    }

    @Test func contractArtifactsNotArrayIsReadError() throws {
        let folder = try makeFolder("artifacts-contracts-scalar")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.empty)
        let url = folder.appendingPathComponent("contracts.json")
        let rootScalar = #"[{"id":"c-1","kind":"contract","title":"Договор","artifacts":"строка","children":[]}]"#
        try Data(rootScalar.utf8).write(to: url)
        var error = try #require(deskError { _ = try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "contracts.json: artifacts должны быть списком")

        let nestedScalar = #"[{"id":"c-1","kind":"contract","title":"Договор","children":[{"id":"c-2","kind":"amendment","title":"Доп","artifacts":{"id":"x"},"children":[]}]}]"#
        try Data(nestedScalar.utf8).write(to: url)
        error = try #require(deskError { _ = try FileAvedoStore(directory: folder).load() })
        #expect(error.description == "contracts.json: artifacts должны быть списком")

        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.contracts.isEmpty)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }

    @Test func contractArtifactsSkipInvalidElementsAndDuplicates() throws {
        let folder = try makeFolder("artifacts-contracts-clean")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.empty)
        let json = """
        [{
          "id": "c-1",
          "kind": "contract",
          "title": "Договор",
          "artifacts": [
            {"id": "\(artifactID1)", "title": "Первый"},
            {"id": "\(artifactID1)", "title": "Второй"},
            {"id": "not-a-uuid", "title": "Мусор"},
            {"id": "\(artifactID2)"},
            "строка",
            {"title": "Без id"},
            {"id": "\(artifactID1)", "title": "Третий"},
            {}
          ],
          "children": []
        }]
        """
        try Data(json.utf8).write(to: folder.appendingPathComponent("contracts.json"))
        let loaded = try FileAvedoStore(directory: folder).load()
        let node = try #require(loaded.contracts.first)
        #expect(node.artifacts == [
            ArtifactLink(id: artifactID1, title: "Первый"),
            ArtifactLink(id: artifactID2, title: ""),
        ])
        #expect(node.children.isEmpty)
    }

    // MARK: - Сквозная привязка: пути остаются только в реестре

    @Test func boundArtifactPathsStayOutOfTaskAndContractFiles() throws {
        let folder = try makeFolder("artifacts-privacy-data")
        let docs = try makeFolder("artifacts-privacy-docs")
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: docs)
        }
        let file = docs.appendingPathComponent("Договор D-010.pdf")
        try Data("pdf".utf8).write(to: file)
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [WorkCard(id: "T-1", title: "Задача", column: .new, quadrant: 1)]
        snapshot.contracts = [ContractNode(id: "c-1", kind: .contract, title: "Договор")]
        try FileAvedoStore(directory: folder).save(snapshot)

        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        let mapURL = folder.appendingPathComponent("artifacts-map.json")
        model.artifactsMapFileURL = mapURL
        let link = try #require(model.addArtifact(url: file))
        #expect(model.bindArtifact(to: "T-1", link: link))
        #expect(model.bindArtifact(toContract: "c-1", link: link))

        let mapText = try String(contentsOf: mapURL, encoding: .utf8)
        #expect(mapText.contains(link.title))
        let savedMap = ArtifactsMap.load(from: mapURL)
        #expect(savedMap.record(id: link.id)?.path == standardPath(file))
        let taskText = try String(contentsOf: folder.appendingPathComponent("tasks/T-1.md"), encoding: .utf8)
        let contractsText = try String(contentsOf: folder.appendingPathComponent("contracts.json"), encoding: .utf8)
        for text in [taskText, contractsText] {
            #expect(!text.contains(docs.path))
            #expect(!text.contains("bookmark"))
            #expect(!text.contains("\"path\""))
            #expect(text.contains(link.id))
            #expect(text.contains(link.title))
        }

        let reloaded = try FileAvedoStore(directory: folder).load()
        #expect(reloaded.cards[0].artifacts == [link])
        #expect(reloaded.contracts[0].artifacts == [link])
    }
}
