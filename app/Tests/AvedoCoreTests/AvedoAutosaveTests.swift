import Testing
@testable import AvedoCore

@MainActor
struct AvedoAutosaveTests {
    @Test func scheduledWriteRunsAfterDelayAndOnlyOnce() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 1 })
        #expect(writes == 0)
        #expect(autosave.isScheduled)
        await autosave.waitForScheduled()
        #expect(writes == 1)
        #expect(autosave.isScheduled == false)
    }

    @Test func rescheduleKeepsOnlyTheLastChange() async {
        let autosave = AvedoAutosave(delay: .milliseconds(30))
        var writes: [Int] = []
        autosave.schedule(check: { true }, write: { writes.append(1) })
        autosave.schedule(check: { true }, write: { writes.append(2) })
        await autosave.waitForScheduled()
        #expect(writes == [2])
    }

    @Test func invalidDraftIsNotWritten() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        var valid = false
        autosave.schedule(check: { valid }, write: { writes += 1 })
        await autosave.waitForScheduled()
        #expect(writes == 0)

        valid = true
        autosave.schedule(check: { valid }, write: { writes += 1 })
        await autosave.waitForScheduled()
        #expect(writes == 1)
    }

    @Test func flushWritesImmediatelyAndCancelsTheTimer() async {
        let autosave = AvedoAutosave(delay: .milliseconds(40))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 40 })
        let scheduled = autosave.task
        autosave.flush(check: { true }, write: { writes += 1 })
        #expect(writes == 1)
        #expect(autosave.isScheduled == false)
        await scheduled?.value
        #expect(writes == 1)
    }

    @Test func flushOfInvalidDraftWritesNothing() {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.flush(check: { false }, write: { writes += 1 })
        #expect(writes == 0)
    }

    @Test func cancelDropsTheScheduledWrite() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 1 })
        let scheduled = autosave.task
        autosave.cancel()
        await scheduled?.value
        #expect(writes == 0)
        #expect(autosave.isScheduled == false)
    }

    // MARK: - Статус и отмена

    @Test func pendingBecomesSavedAfterDelay() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(
            validation: { nil },
            needsSave: { true },
            save: { writes += 1; return .saved() }
        )
        #expect(autosave.state == .pending)
        #expect(autosave.isScheduled)
        await autosave.waitForScheduled()
        #expect(writes == 1)
        #expect(autosave.state == .saved)
        #expect(autosave.canUndo == false)
    }

    @Test func invalidDraftShowsReasonAndDoesNotWrite() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(
            validation: { "Впишите название." },
            needsSave: { true },
            save: { writes += 1; return .saved() }
        )
        #expect(autosave.state == .invalid("Впишите название."))
        #expect(autosave.state.isInvalid)
        #expect(autosave.state.reason == "Впишите название.")
        #expect(autosave.isScheduled == false)
        await autosave.waitForScheduled()
        #expect(writes == 0)
    }

    @Test func flushOfInvalidDraftReturnsFalseAndKeepsTheDraft() {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        let closed = autosave.flush(
            validation: { "Заполните условия." },
            needsSave: { true },
            save: { writes += 1; return .saved() }
        )
        #expect(closed == false)
        #expect(writes == 0)
        #expect(autosave.state == .invalid("Заполните условия."))
    }

    @Test func flushWritesValidDraftAndAllowsClosing() {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        let closed = autosave.flush(
            validation: { nil },
            needsSave: { true },
            save: { writes += 1; return .saved() }
        )
        #expect(closed)
        #expect(writes == 1)
        #expect(autosave.state == .saved)
    }

    @Test func flushWithoutChangesClosesWithoutWriting() {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var writes = 0
        let closed = autosave.flush(
            validation: { nil },
            needsSave: { false },
            save: { writes += 1; return .saved() }
        )
        #expect(closed)
        #expect(writes == 0)
    }

    @Test func savedDraftCanBeUndoneOnce() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var stored = "A"
        var draft = "B"
        autosave.schedule(
            validation: { nil },
            needsSave: { draft != stored },
            save: {
                let previous = stored
                stored = draft
                return .saved(undo: { stored = previous; return true })
            }
        )
        await autosave.waitForScheduled()
        #expect(stored == "B")
        #expect(autosave.state == .saved)
        #expect(autosave.canUndo)
        #expect(autosave.undo())
        #expect(stored == "A")
        #expect(autosave.canUndo == false)
        #expect(autosave.undo() == false)
        #expect(autosave.state == .saved)
    }

    @Test func undoingWithoutSaveIsUnavailable() {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        #expect(autosave.undo() == false)
        #expect(autosave.canUndo == false)
    }

    @Test func failedSaveShowsNotSaved() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        autosave.schedule(
            validation: { nil },
            needsSave: { true },
            save: { .failed("Не удалось сохранить.") }
        )
        await autosave.waitForScheduled()
        #expect(autosave.state == .failed("Не удалось сохранить."))
        #expect(autosave.state.reason == "Не удалось сохранить.")
        #expect(autosave.canUndo == false)
    }

    @Test func typingAfterSavedShowsPendingAgain() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var stored = "A"
        var draft = "B"
        func schedule() {
            autosave.schedule(
                validation: { nil },
                needsSave: { draft != stored },
                save: { stored = draft; return .saved() }
            )
        }
        schedule()
        await autosave.waitForScheduled()
        #expect(autosave.state == .saved)
        draft = "C"
        schedule()
        #expect(autosave.state == .pending)
        await autosave.waitForScheduled()
        #expect(stored == "C")
        #expect(autosave.state == .saved)
    }

    @Test func revertingToSavedValueMarksItSaved() async {
        let autosave = AvedoAutosave(delay: .milliseconds(20))
        var draft = "B"
        autosave.schedule(
            validation: { nil },
            needsSave: { draft != "A" },
            save: { .saved() }
        )
        #expect(autosave.state == .pending)
        draft = "A"
        autosave.schedule(
            validation: { nil },
            needsSave: { draft != "A" },
            save: { .saved() }
        )
        #expect(autosave.state != .idle)
        await autosave.waitForScheduled()
        #expect(autosave.state == .saved)
    }
}

@MainActor
struct AvedoAutosaveSnapshotTests {
    @Test func undoRestoresPreviousValue() {
        let snapshot = AvedoAutosaveSnapshot(before: "A", after: "B")
        var value = "B"
        #expect(snapshot.undo(current: value) { value = $0 })
        #expect(value == "A")
    }

    @Test func undoRefusesForeignChange() {
        let snapshot = AvedoAutosaveSnapshot(before: "A", after: "B")
        var value = "C"
        #expect(snapshot.undo(current: value) { value = $0 } == false)
        #expect(value == "C")
    }

    @Test func undoUsesCustomEquality() {
        let snapshot = AvedoAutosaveSnapshot(before: 1, after: 2, equals: { $0 % 2 == $1 % 2 })
        var value = 4
        #expect(snapshot.undo(current: value) { value = $0 })
        #expect(value == 1)
    }

    @Test func undoWithoutCurrentValueRefuses() {
        let snapshot = AvedoAutosaveSnapshot(before: "A", after: "B")
        var restored = false
        #expect(snapshot.undo(current: nil) { _ in restored = true } == false)
        #expect(restored == false)
    }
}
