import Foundation
import Testing
@testable import AvedoCore

struct DecisionGroupTests {
    @Test func legacyMoneyGroupReadsAsManage() {
        #expect(DecisionGroup(rawValue: "manage") == .manage)
        #expect(DecisionGroup(rawValue: "money") == .manage)
        #expect(DecisionGroup(rawValue: "unknown") == nil)
    }

    @Test func legacyMoneyGroupDecodesAndEncodesAsManage() throws {
        let decoded = try JSONDecoder().decode(DecisionGroup.self, from: Data(#""money""#.utf8))
        #expect(decoded == .manage)
        let encoded = try JSONEncoder().encode(decoded)
        #expect(String(decoding: encoded, as: UTF8.self) == #""manage""#)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DecisionGroup.self, from: Data(#""unknown""#.utf8))
        }
    }
}
