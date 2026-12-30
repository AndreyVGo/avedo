import Foundation
import JavaScriptCore
import Testing
@testable import AvedoCore

struct ScriptSyntaxTests {
    private func assertParses(_ source: String, label: String) {
        guard let context = JSContext() else {
            Issue.record("\(label): не удалось создать JS-контекст")
            return
        }
        guard let data = try? JSONSerialization.data(withJSONObject: [source]),
              let array = String(data: data, encoding: .utf8) else {
            Issue.record("\(label): не удалось подготовить строку")
            return
        }
        let argument = String(array.dropFirst().dropLast())
        _ = context.evaluateScript("new Function(\(argument))")
        if let exception = context.exception {
            Issue.record("\(label): \(exception.toString() ?? "синтаксическая ошибка")")
        }
    }

    @Test func mailScriptParsesAsJavaScript() {
        assertParses(MailScript.source, label: "MailScript.source")
    }

    @Test func notesScriptParsesAsJavaScript() {
        assertParses(NotesScript.source, label: "NotesScript.source")
    }
}
