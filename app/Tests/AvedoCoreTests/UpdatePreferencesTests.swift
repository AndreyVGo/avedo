import Foundation
import Testing
@testable import AvedoCore

struct UpdatePreferencesTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "avedo-update-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func automaticUpdatesAreOnByDefault() {
        let preferences = UpdatePreferences(defaults: makeDefaults())
        #expect(preferences.automaticUpdates)
    }

    @Test func automaticUpdatesAreStored() {
        let defaults = makeDefaults()
        let preferences = UpdatePreferences(defaults: defaults)
        preferences.automaticUpdates = false
        #expect(UpdatePreferences(defaults: defaults).automaticUpdates == false)
        preferences.automaticUpdates = true
        #expect(UpdatePreferences(defaults: defaults).automaticUpdates)
    }

    @Test func notesAreShownOncePerVersionAndBuild() {
        let defaults = makeDefaults()
        let preferences = UpdatePreferences(defaults: defaults)
        #expect(preferences.shouldPresentNotes(for: "0.4.0", build: "7"))
        preferences.markNotesPresented(for: "0.4.0", build: "7")
        #expect(!preferences.shouldPresentNotes(for: "0.4.0", build: "7"))
        #expect(preferences.shouldPresentNotes(for: "0.5.0", build: "7"))
        #expect(!preferences.shouldPresentNotes(for: "", build: "7"))
    }

    @Test func newBuildOfSameVersionShowsItsOwnNotes() {
        let defaults = makeDefaults()
        let preferences = UpdatePreferences(defaults: defaults)
        preferences.markNotesPresented(for: "0.4.0", build: "7")
        #expect(preferences.shouldPresentNotes(for: "0.4.0", build: "8"))
        preferences.markNotesPresented(for: "0.4.0", build: "8")
        #expect(!preferences.shouldPresentNotes(for: "0.4.0", build: "8"))
        #expect(preferences.shouldPresentNotes(for: "0.4.0", build: "9"))
    }

    @Test func notesWithoutBuildUseVersionOnly() {
        let defaults = makeDefaults()
        let preferences = UpdatePreferences(defaults: defaults)
        #expect(preferences.shouldPresentNotes(for: "0.4.0", build: ""))
        preferences.markNotesPresented(for: "0.4.0", build: " ")
        #expect(!preferences.shouldPresentNotes(for: "0.4.0", build: ""))
    }
}
