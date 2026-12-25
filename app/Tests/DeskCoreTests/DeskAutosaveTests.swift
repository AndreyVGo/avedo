import Testing
@testable import DeskCore

@MainActor
struct DeskAutosaveTests {
    @Test func scheduledWriteRunsAfterDelayAndOnlyOnce() async {
        let autosave = DeskAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 1 })
        #expect(writes == 0)
        #expect(autosave.isScheduled)
        await autosave.waitForScheduled()
        #expect(writes == 1)
        #expect(autosave.isScheduled == false)
    }

    @Test func rescheduleKeepsOnlyTheLastChange() async {
        let autosave = DeskAutosave(delay: .milliseconds(30))
        var writes: [Int] = []
        autosave.schedule(check: { true }, write: { writes.append(1) })
        autosave.schedule(check: { true }, write: { writes.append(2) })
        await autosave.waitForScheduled()
        #expect(writes == [2])
    }

    @Test func invalidDraftIsNotWritten() async {
        let autosave = DeskAutosave(delay: .milliseconds(20))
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
        let autosave = DeskAutosave(delay: .milliseconds(40))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 40 })
        autosave.flush(check: { true }, write: { writes += 1 })
        #expect(writes == 1)
        #expect(autosave.isScheduled == false)
        try? await Task.sleep(for: .milliseconds(90))
        #expect(writes == 1)
    }

    @Test func flushOfInvalidDraftWritesNothing() {
        let autosave = DeskAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.flush(check: { false }, write: { writes += 1 })
        #expect(writes == 0)
    }

    @Test func cancelDropsTheScheduledWrite() async {
        let autosave = DeskAutosave(delay: .milliseconds(20))
        var writes = 0
        autosave.schedule(check: { true }, write: { writes += 1 })
        autosave.cancel()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(writes == 0)
        #expect(autosave.isScheduled == false)
    }
}
