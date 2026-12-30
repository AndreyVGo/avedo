import Foundation
import Testing
@testable import AvedoCore

struct UpdateNotesTests {
    private let bothLanguages = """
    ## Avedo 0.4.0

    ### English
    - Automatic updates.
    - What's New window.

    ### Русский
    - Автообновление.
    - Окно «Что изменилось».
    """

    @Test func parsesBothLanguageSections() {
        let sections = UpdateReleaseNotesText.sections(in: bothLanguages)
        #expect(sections["en"] == "- Automatic updates.\n- What's New window.")
        #expect(sections["ru"] == "- Автообновление.\n- Окно «Что изменилось».")
    }

    @Test func bodyFollowsLanguageCode() {
        let notes = UpdateReleaseNotes(version: "0.4.0", text: bothLanguages)
        #expect(notes.body(languageCode: "en").contains("Automatic updates"))
        #expect(notes.body(languageCode: "ru").contains("Автообновление"))
        #expect(notes.body(languageCode: "ru-RU").contains("Автообновление"))
    }

    @Test func headingIsCaseInsensitiveAndAllowsExtraHashes() {
        let text = """
        ### ENGLISH
        English text.

        #### русский
        Русский текст.
        """
        let sections = UpdateReleaseNotesText.sections(in: text)
        #expect(sections["en"] == "English text.")
        #expect(sections["ru"] == "Русский текст.")
    }

    @Test func fallsBackToOtherLanguageWhenOneIsMissing() {
        let text = "### English\nOnly English."
        let notes = UpdateReleaseNotes(version: "0.4.0", text: text)
        #expect(notes.body(languageCode: "ru") == "Only English.")
    }

    @Test func textWithoutHeadingsIsShownInBothLanguages() {
        let notes = UpdateReleaseNotes(version: "0.4.0", text: "Просто заметка.\nВторая строка.")
        #expect(notes.body(languageCode: "en") == "Просто заметка.\nВторая строка.")
        #expect(notes.body(languageCode: "ru") == "Просто заметка.\nВторая строка.")
    }

    @Test func emptyTextGivesEmptyBody() {
        let notes = UpdateReleaseNotes(version: "0.4.0", text: "  \n")
        #expect(notes.body(languageCode: "ru").isEmpty)
        #expect(UpdateReleaseNotesText.sections(in: "").isEmpty)
    }

    @Test func notesKeepBuildForSameShortVersion() throws {
        let notes = UpdateReleaseNotes(version: "0.4.0", text: bothLanguages, buildVersion: "8")
        #expect(notes.version == "0.4.0")
        #expect(notes.buildVersion == "8")

        let data = try JSONEncoder().encode(notes)
        #expect(try JSONDecoder().decode(UpdateReleaseNotes.self, from: data) == notes)
    }

    @Test func preambleBeforeSectionsIsIgnored() {
        let notes = UpdateReleaseNotes(version: "0.4.0", text: bothLanguages)
        #expect(!notes.body(languageCode: "en").contains("Avedo 0.4.0"))
        #expect(!notes.body(languageCode: "en").contains("##"))
    }
}
