import DeskCore
import DeskData
import Foundation
import Testing

let emptyRates = #"{"hours":"","client":"","internal":""}"#

func makeFolder(_ label: String = "desk") throws -> URL {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

func writeDesk(
    to folder: URL,
    cardID: String? = "T-9",
    section: String = "tasks",
    rates: String = emptyRates,
    taskID: String? = "T-9",
    column: String = "new",
    title: String = "Временная",
    header: String = ""
) throws {
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("tasks"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("decisions"), withIntermediateDirectories: true)
    try Data(rates.utf8).write(to: folder.appendingPathComponent("rates.json"))
    try Data(#"{"nodes":[]}"#.utf8).write(to: folder.appendingPathComponent("tree.json"))
    let card = cardID.map { "\"\($0)\"" } ?? "null"
    let settings = """
    {"cardID":\(card),"expanded":[],"section":"\(section)","showClosed":false,"showManage":true,"showMoney":true,"showProject":true,"taskLayout":"board"}
    """
    try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
    guard let taskID else { return }
    let task = """
    ---
    id: \(taskID)
    order: 0
    column: \(column)
    quadrant: 1
    \(header)---

    \(title)
    """
    try Data(task.utf8).write(to: folder.appendingPathComponent("tasks/\(taskID).md"))
}

func writeHandDesk(to folder: URL, rates: String) throws {
    try writeDesk(
        to: folder,
        cardID: "T-1",
        section: "today",
        rates: rates,
        taskID: "T-1",
        column: "back",
        title: "Проверка файла"
    )
}

@MainActor
func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(5.0)
    while !condition(), Date() < deadline {
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(condition())
}

func fileNumber(_ url: URL) throws -> NSNumber {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    guard let number = attributes[.systemFileNumber] as? NSNumber else {
        throw DeskDataError("нет номера файла")
    }
    return number
}
