import Foundation
import Testing
@testable import AvedoCore

struct ArtifactsSpaceTests {
    private func registry(_ records: [ArtifactRecord]) -> ArtifactsMap {
        ArtifactsMap(entries: Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) }))
    }

    private func record(
        _ id: String,
        _ title: String,
        kind: String? = "com.adobe.pdf",
        size: Int64 = 100,
        modified: Double = 100
    ) -> ArtifactRecord {
        ArtifactRecord(
            id: id,
            title: title,
            path: "/tmp/\(id)",
            kind: kind,
            size: size,
            modified: modified,
            added: modified
        )
    }

    private var companies: [Company] {
        [
            Company(id: "c1", name: "Компания Альфа", kind: .customer),
            Company(id: "c2", name: "Компания Бета", kind: .vendor),
            Company(id: "c3", name: "Компания без файлов", kind: .contractor),
        ]
    }

    private var contracts: [ContractNode] {
        [
            ContractNode(
                id: "p1",
                kind: .contract,
                title: "Проект Один",
                companyID: "c1",
                artifacts: [ArtifactLink(id: "a1", title: "Документ 1.pdf")],
                children: [
                    ContractNode(
                        id: "p1-amendment",
                        kind: .amendment,
                        title: "Доп. соглашение №1",
                        artifacts: [ArtifactLink(id: "a2", title: "Смета.xlsx")]
                    ),
                ]
            ),
            ContractNode(
                id: "p2",
                kind: .contract,
                title: "Проект Два",
                companyID: "c1",
                artifacts: [ArtifactLink(id: "a4", title: "Приложение.pdf")]
            ),
            ContractNode(
                id: "p3",
                kind: .contract,
                title: "Проект Три",
                companyID: "c2",
                artifacts: [ArtifactLink(id: "a5", title: "Задание.pdf")]
            ),
        ]
    }

    private var cards: [WorkCard] {
        [
            WorkCard(
                id: "T-1",
                title: "Первая задача",
                column: .work,
                quadrant: 1,
                artifacts: [ArtifactLink(id: "a8", title: "ТЗ.pdf")]
            ),
            WorkCard(
                id: "T-2",
                title: "Вторая задача",
                column: .work,
                quadrant: 1,
                artifacts: [ArtifactLink(id: "a9", title: "Документ 2.pdf")]
            ),
        ]
    }

    private var map: ArtifactsMap {
        registry([
            record("a1", "Документ 1.pdf", kind: "com.adobe.pdf", size: 240_000, modified: 500),
            record("a2", "Смета.xlsx", kind: "public.spreadsheet", size: 86_000, modified: 400),
            record("a4", "Приложение.pdf", kind: "com.adobe.pdf", size: 310_000, modified: 100),
            record("a5", "Задание.pdf", kind: "com.adobe.pdf", size: 190_000, modified: 100),
            record("a8", "ТЗ.pdf", kind: "com.adobe.pdf", size: 1_100_000, modified: 300),
            record("a9", "Документ 2.pdf", kind: "com.adobe.pdf", size: 420_000, modified: 200),
            record("a10", "Черновик.docx", kind: "org.openxmlformats.wordprocessingml.document", size: 20_000, modified: 50),
            record("a11", "Старая смета.xlsx", kind: "public.spreadsheet", size: 48_000, modified: 40),
        ])
    }

    private func space() -> ArtifactSpace {
        ArtifactSpace.build(companies: companies, contracts: contracts, cards: cards, registry: map)
    }

    @Test func buildsCountsAndBranchesOnlyForCompaniesWithArtifacts() {
        let space = space()
        #expect(space.allCount == 8)
        #expect(space.companiesCount == 4)
        #expect(space.tasksCount == 2)
        #expect(space.uncategorizedCount == 2)
        #expect(space.unownedProjectsCount == 0)
        #expect(space.companies.map(\.id).sorted() == ["c1", "c2"])
        #expect(space.companies.first { $0.id == "c1" }?.count == 3)
        #expect(space.companies.first { $0.id == "c1" }?.projects.map(\.id) == ["p1", "p2"])
        #expect(space.companies.first { $0.id == "c2" }?.projects.map(\.id) == ["p3"])
        #expect(space.tasks.map(\.id) == ["T-1", "T-2"])
        #expect(space.entries.map(\.id) == ["a1", "a2", "a8", "a9", "a5", "a4", "a10", "a11"])
    }

    @Test func companyAndProjectScopesShowTheirArtifacts() {
        let space = space()
        #expect(space.entries(for: .company("c1")).map(\.id).sorted() == ["a1", "a2", "a4"])
        #expect(space.entries(for: .project("p1")).map(\.id).sorted() == ["a1", "a2"])
        #expect(space.entries(for: .project("p2")).map(\.id) == ["a4"])
        #expect(space.entries(for: .company("c2")).map(\.id) == ["a5"])
        #expect(space.entries(for: .task("T-1")).map(\.id) == ["a8"])
        #expect(space.entries(for: .tasks).map(\.id).sorted() == ["a8", "a9"])
        #expect(space.entries(for: .unlinked).map(\.id).sorted() == ["a10", "a11"])
        #expect(space.entries(for: .all).count == 8)
        #expect(space.entries(for: .companies).map(\.id).sorted() == ["a1", "a2", "a4", "a5"])
    }

    @Test func projectContextIncludesNodeOfChildArtifact() {
        let space = space()
        let entry = space.entries.first { $0.id == "a2" }
        #expect(entry?.contexts.first?.companyName == "Компания Альфа")
        #expect(entry?.contexts.first?.projectTitle == "Проект Один")
        #expect(entry?.contexts.first?.nodeTitle == "Доп. соглашение №1")
        let contexts = entry.map { space.contexts(for: $0, in: .project("p1")) } ?? []
        #expect(contexts.map(\.nodeTitle) == ["Доп. соглашение №1"])
    }

    @Test func duplicateLinkShownOnceAndCountsOnce() {
        let shared = ArtifactLink(id: "a1", title: "Документ 1.pdf")
        let duplicateRoot = ContractNode(
            id: "p1",
            kind: .contract,
            title: "Проект Один",
            companyID: "c1",
            artifacts: [shared],
            children: [
                ContractNode(
                    id: "p1-work",
                    kind: .work,
                    title: "Работа",
                    artifacts: [shared],
                    // Та же ссылка в другом узле не должна раздувать счётчики.
                ),
            ]
        )
        let space = ArtifactSpace.build(
            companies: companies,
            contracts: [duplicateRoot],
            cards: [WorkCard(id: "T-1", title: "Задача", column: .work, quadrant: 1, artifacts: [shared])],
            registry: registry([record("a1", "Документ 1.pdf", size: 240_000, modified: 500)])
        )
        #expect(space.allCount == 1)
        #expect(space.companiesCount == 1)
        #expect(space.tasksCount == 1)
        #expect(space.companies.first?.count == 1)
        #expect(space.entries(for: .all).count == 1)
        #expect(space.entries(for: .project("p1")).count == 1)
        #expect(space.entries.first?.contexts.count == 3)
    }

    @Test func searchAndTypeFilterWorkInScope() {
        let space = space()
        #expect(space.entries(for: .all, query: "смета").map(\.id).sorted() == ["a11", "a2"])
        #expect(space.entries(for: .company("c1"), query: "альфа").map(\.id).sorted() == ["a1", "a2", "a4"])
        #expect(space.entries(for: .all, query: "Три").map(\.id) == ["a5"])
        #expect(space.entries(for: .all, query: "T-1").map(\.id) == ["a8"])
        #expect(space.entries(for: .all, type: .spreadsheet).map(\.id).sorted() == ["a11", "a2"])
        #expect(space.entries(for: .all, type: .image).isEmpty)
        #expect(space.entries(for: .all, type: .pdf).count == 5)
    }

    @Test func brokenLinkStaysVisibleUnderItsProjectAndKeepsTypeByTitle() {
        let contract = ContractNode(
            id: "p1",
            kind: .contract,
            title: "Проект Один",
            companyID: "c1",
            artifacts: [ArtifactLink(id: "missing-id", title: "Пропавший файл.pdf")]
        )
        let space = ArtifactSpace.build(companies: companies, contracts: [contract], cards: [], registry: ArtifactsMap())
        #expect(space.allCount == 1)
        #expect(space.companiesCount == 1)
        let entry = space.entries(for: .project("p1")).first
        #expect(entry?.title == "Пропавший файл.pdf")
        #expect(entry?.path == "")
        // Битая ссылка без UTType всё равно фильтруется как PDF по расширению в названии.
        #expect(space.entries(for: .project("p1"), type: .pdf).map(\.id) == ["missing-id"])
        #expect(space.entries(for: .project("p1"), type: .other).isEmpty)
    }

    @Test func projectWithoutCompanyGetsItsOwnBranchAndScope() {
        let contract = ContractNode(
            id: "p9",
            kind: .contract,
            title: "Проект без заказчика",
            companyID: nil,
            artifacts: [ArtifactLink(id: "a1", title: "Документ 1.pdf")]
        )
        let space = ArtifactSpace.build(companies: companies, contracts: [contract], cards: [], registry: map)
        #expect(space.allCount == 8)
        #expect(space.companiesCount == 0)
        #expect(space.unownedProjectsCount == 1)
        #expect(space.companies.isEmpty)
        #expect(space.unownedProjects.map(\.id) == ["p9"])
        #expect(space.unownedProjects.first?.count == 1)
        #expect(space.entries(for: .unownedProjects).map(\.id) == ["a1"])
        #expect(space.entries(for: .project("p9")).map(\.id) == ["a1"])
        #expect(space.entries(for: .unlinked).count == 7)
    }

    @Test func unknownOrChildCompanyDoesNotMoveArtifactBetweenCompanies() {
        let contract = ContractNode(
            id: "p1",
            kind: .contract,
            title: "Проект Один",
            companyID: "c1",
            children: [
                ContractNode(
                    id: "p1-work",
                    kind: .work,
                    title: "Работа",
                    companyID: "c2",
                    artifacts: [ArtifactLink(id: "a1", title: "Документ 1.pdf")]
                ),
            ]
        )
        let space = ArtifactSpace.build(companies: companies, contracts: [contract], cards: [], registry: map)
        #expect(space.entries(for: .company("c1")).map(\.id) == ["a1"])
        #expect(space.entries(for: .company("c2")).isEmpty)
        #expect(space.companies.map(\.id) == ["c1"])
        #expect(space.entries(for: .project("p1")).first?.contexts.first?.companyName == "Компания Альфа")
    }

    @Test func duplicateTaskTitlesStaySeparateTasksByID() {
        let first = WorkCard(id: "T-1", title: "Одинаковая", column: .work, quadrant: 1, artifacts: [ArtifactLink(id: "a8", title: "ТЗ.pdf")])
        let second = WorkCard(id: "T-2", title: "Одинаковая", column: .work, quadrant: 1, artifacts: [ArtifactLink(id: "a9", title: "Документ 2.pdf")])
        let space = ArtifactSpace.build(companies: companies, contracts: [], cards: [first, second], registry: map)
        #expect(space.tasks.map(\.id) == ["T-1", "T-2"])
        #expect(space.entries(for: .task("T-1")).map(\.id) == ["a8"])
        #expect(space.entries(for: .task("T-2")).map(\.id) == ["a9"])
    }

    @Test func typeFilterOtherAndMissingKindUseTitleFallback() {
        let custom = ArtifactRecord(id: "x1", title: "Архив.bin", path: "/tmp/x1", kind: "public.data", size: 10, modified: 10, added: 10)
        let noKind = ArtifactRecord(id: "x2", title: "Скан.pdf", path: "/tmp/x2", kind: nil, size: 10, modified: 9, added: 9)
        let space = ArtifactSpace.build(
            companies: [],
            contracts: [],
            cards: [],
            registry: ArtifactsMap(entries: ["x1": custom, "x2": noKind])
        )
        #expect(space.entries(for: .all, type: .other).map(\.id) == ["x1"])
        #expect(space.entries(for: .all, type: .pdf).map(\.id) == ["x2"])
    }

    @Test func availabilityFilterAndCountsWorkInScope() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("artifacts-availability-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let presentFile = dir.appendingPathComponent("Есть.pdf")
        try Data("x".utf8).write(to: presentFile)
        let present = ArtifactRecord(
            id: "present",
            title: "Есть.pdf",
            path: presentFile.path,
            kind: "com.adobe.pdf",
            size: 10,
            modified: 200,
            added: 200
        )
        let missing = ArtifactRecord(
            id: "missing",
            title: "Нет.pdf",
            path: dir.appendingPathComponent("Нет.pdf").path,
            kind: "com.adobe.pdf",
            size: 10,
            modified: 100,
            added: 100
        )
        let contract = ContractNode(
            id: "p1",
            kind: .contract,
            title: "Проект",
            companyID: "c1",
            artifacts: [
                ArtifactLink(id: "present", title: "Есть.pdf"),
                ArtifactLink(id: "missing", title: "Нет.pdf"),
            ]
        )
        let space = ArtifactSpace.build(
            companies: [Company(id: "c1", name: "Компания", kind: .customer)],
            contracts: [contract],
            cards: [],
            registry: ArtifactsMap(entries: ["present": present, "missing": missing])
        )
        #expect(space.missingCount == 1)
        #expect(space.entries(for: .all, availability: .available).map(\.id) == ["present"])
        #expect(space.entries(for: .all, availability: .missing).map(\.id) == ["missing"])
        #expect(space.entries(for: .all, query: "есть", availability: .available).map(\.id) == ["present"])
        #expect(space.entries(for: .all, query: "есть", availability: .missing).isEmpty)
        #expect(space.entries(for: .project("p1"), type: .pdf, availability: .available).map(\.id) == ["present"])
        let all = space.availabilityCounts(for: .all)
        #expect(all.all == 2)
        #expect(all.available == 1)
        #expect(all.missing == 1)
        let filtered = space.availabilityCounts(for: .all, query: "есть")
        #expect(filtered.all == 1)
        #expect(filtered.available == 1)
        #expect(filtered.missing == 0)
        let pdfs = space.availabilityCounts(for: .company("c1"), type: .pdf)
        #expect(pdfs.all == 2)
        #expect(pdfs.available == 1)
        #expect(pdfs.missing == 1)
    }
}
