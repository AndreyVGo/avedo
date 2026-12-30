import Foundation
import Testing
@testable import AvedoCore

struct GlobalSearchSemanticPolicyTests {
    private func hit(_ kind: VectorSourceKind, _ id: String, _ score: Float) -> SemanticHit {
        SemanticHit(kind: kind, sourceID: id, title: id, excerpt: "", score: score)
    }

    @Test func shortAndEmptyQueriesAreNotInformative() {
        #expect(!GlobalSearchSemanticPolicy.isInformative(""))
        #expect(!GlobalSearchSemanticPolicy.isInformative("   "))
        #expect(!GlobalSearchSemanticPolicy.isInformative("а"))
        #expect(!GlobalSearchSemanticPolicy.isInformative("да"))
        #expect(!GlobalSearchSemanticPolicy.isInformative("..."))
        #expect(!GlobalSearchSemanticPolicy.isInformative("!?"))
        #expect(GlobalSearchSemanticPolicy.isInformative("план"))
        #expect(GlobalSearchSemanticPolicy.isInformative("smoke-check"))
        #expect(!GlobalSearchSemanticPolicy.isInformative("42"))
        #expect(GlobalSearchSemanticPolicy.isInformative("2026"))
    }

    @Test func lowScoresAreCutByAbsoluteThreshold() {
        let hits = [hit(.task, "T-1", 0.3), hit(.task, "T-2", 0.2)]
        #expect(GlobalSearchSemanticPolicy.select(hits, existing: []).isEmpty)
    }

    @Test func relativeThresholdCutsTheTail() {
        let hits = [
            hit(.task, "T-1", 0.80),
            hit(.task, "T-2", 0.75),
            hit(.task, "T-3", 0.55),
            hit(.task, "T-4", 0.46),
        ]
        let selected = GlobalSearchSemanticPolicy.select(hits, existing: [])
        #expect(selected.map(\.sourceID) == ["T-1", "T-2"])
    }

    @Test func perKindTopScoresDoNotCutEachOther() {
        let hits = [hit(.task, "T-1", 0.9), hit(.note, "N-1", 0.5)]
        let selected = GlobalSearchSemanticPolicy.select(hits, existing: [])
        #expect(selected.map(\.sourceID) == ["T-1", "N-1"])
    }

    @Test func atMostFiveSemanticRowsPerKind() {
        let hits = (1 ... 8).map { hit(.task, "T-\($0)", 0.9) }
        let selected = GlobalSearchSemanticPolicy.select(hits, existing: [])
        #expect(selected.count == GlobalSearchSemanticPolicy.maxPerGroup)
        #expect(Set(selected.map(\.sourceID)).count == selected.count)
    }

    @Test func existingLexicalRowsAreNotDuplicated() {
        let hits = [hit(.task, "T-1", 0.9), hit(.task, "T-2", 0.85), hit(.note, "N-1", 0.5)]
        let selected = GlobalSearchSemanticPolicy.select(hits, existing: ["task:T-1"])
        #expect(selected.map(\.sourceID) == ["T-2", "N-1"])
    }

    @Test func emptyInputIsEmpty() {
        #expect(GlobalSearchSemanticPolicy.select([], existing: []).isEmpty)
    }
}
