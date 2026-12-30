import Foundation
import Testing
@testable import AvedoCore

struct MCPWireTests {
    @Test func serverStatusTitlesAndRunningFlag() {
        #expect(!MCPServerStatus.off.isRunning)
        #expect(MCPServerStatus.off.title == deskLocalized("Не запущен"))
        #expect(MCPServerStatus.running.isRunning)
        #expect(MCPServerStatus.running.title == deskLocalized("Запущен · ожидает подключения"))
        let failed = MCPServerStatus.error("нет доступа")
        #expect(!failed.isRunning)
        #expect(failed.title.contains("нет доступа"))
    }

    @Test func outcomeOkAndFailure() {
        let ok = MCPAPIOutcome.ok(["x": 1])
        #expect(ok.isSuccess)
        #expect(ok.errorCode == nil)
        #expect(ok.errorMessage == nil)
        #expect((ok.result as? [String: Int])?["x"] == 1)

        let failure = MCPAPIOutcome.failure(MCPWireErrorCode.unavailable, "Позже")
        #expect(!failure.isSuccess)
        #expect(failure.errorCode == MCPWireErrorCode.unavailable)
        #expect(failure.errorMessage == "Позже")
        #expect(failure.result == nil)
    }

    @Test func jsonSuccessFailureAndInvalidObject() throws {
        let success = try #require(MCPWireJSON.success(id: "a1", value: ["x": "y"]))
        let successObject = try #require(JSONSerialization.jsonObject(with: success) as? [String: Any])
        #expect(successObject["v"] as? Int == MCPWireConstants.version)
        #expect(successObject["id"] as? String == "a1")
        #expect(successObject["ok"] as? Bool == true)
        #expect((successObject["result"] as? [String: String])?["x"] == "y")

        let nilValue = try #require(MCPWireJSON.success(id: "a2", value: nil))
        let nilObject = try #require(JSONSerialization.jsonObject(with: nilValue) as? [String: Any])
        #expect(nilObject["result"] is NSNull)

        let failure = try #require(MCPWireJSON.failure(id: "b1", code: "bad", message: "Ошибка"))
        let failureObject = try #require(JSONSerialization.jsonObject(with: failure) as? [String: Any])
        #expect(failureObject["ok"] as? Bool == false)
        let error = try #require(failureObject["error"] as? [String: String])
        #expect(error["code"] == "bad")
        #expect(error["message"] == "Ошибка")

        #expect(MCPWireJSON.encode(["date": Date()]) == nil)
    }

    @Test func argumentReaderHandlesPresenceNullAndUnknownKeys() throws {
        let reader = MCPArgumentReader([
            "text": "  значение  ",
            "blank": "   ",
            "number": 42,
            "flag": true,
            "items": ["a", "b"],
            "null": NSNull(),
            "emptyArray": [],
        ])
        #expect(reader.has("text"))
        #expect(reader.has("number"))
        #expect(!reader.has("null"))
        #expect(!reader.has("missing"))
        #expect(reader.isPresent("null"))
        #expect(!reader.isPresent("missing"))
        #expect(reader.isNull("null"))
        #expect(!reader.isNull("text"))

        #expect(try reader.string("text") == "  значение  ")
        #expect(try reader.string("missing") == nil)
        #expect(try reader.string("null") == nil)
        #expect(try reader.requiredString("text") == "значение")
        #expect(try reader.int("number") == 42)
        #expect(try reader.int("missing") == nil)
        #expect(try reader.bool("flag") == true)
        #expect(try reader.bool("missing") == nil)
        #expect(try reader.stringArray("items") == ["a", "b"])
        #expect(try reader.stringArray("missing") == nil)
        #expect(try reader.stringArray("emptyArray") == [])

        do {
            try reader.rejectUnknownKeys(["text", "number", "flag", "items", "null", "emptyArray", "blank"])
        } catch {
            Issue.record("неожиданная ошибка: \(error)")
        }
        #expect(throws: MCPArgumentError.self) {
            try reader.rejectUnknownKeys(["text"])
        }
        do {
            try reader.rejectUnknownKeys(["text"])
        } catch let error as MCPArgumentError {
            #expect(error.message.contains("blank"))
        } catch {
            Issue.record("неожиданная ошибка: \(error)")
        }
    }

    @Test func argumentReaderTypeErrors() {
        let reader = MCPArgumentReader([
            "numberAsString": "42",
            "flagAsString": "true",
            "itemsWithNumber": ["a", 1],
            "text": "x",
            "blank": "   ",
            "flag": true,
        ])

        #expect(throws: MCPArgumentError.self) { _ = try reader.string("flag") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.requiredString("blank") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.requiredString("textMissing") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.int("numberAsString") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.bool("flagAsString") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.stringArray("text") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.stringArray("itemsWithNumber") }
        #expect(throws: MCPArgumentError.self) { _ = try reader.requiredString("flag") }
    }

    @Test func integerParsingRejectsBooleansFractionsAndOutOfRange() {
        #expect(MCPArgumentReader.integer(Int(7)) == 7)
        #expect(MCPArgumentReader.integer(NSNumber(value: 2.0)) == 2)
        #expect(MCPArgumentReader.integer(nil) == nil)
        #expect(MCPArgumentReader.integer(NSNull()) == nil)
        #expect(MCPArgumentReader.integer("42") == nil)
        #expect(MCPArgumentReader.integer(1.5) == nil)
        #expect(MCPArgumentReader.integer(NSNumber(value: true)) == nil)
        #expect(MCPArgumentReader.integer(true) == nil)
        #expect(MCPArgumentReader.integer(NSNumber(value: Double.greatestFiniteMagnitude)) == nil)
        #expect(MCPArgumentReader.integer(NSNumber(value: Double.nan)) == nil)
    }
}
