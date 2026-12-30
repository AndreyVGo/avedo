import Testing
@testable import Avedo

struct AppLanguageTests {
    @Test func defaultLanguageFollowsRussianAndFallsBackToEnglish() {
        #expect(AppLanguage.resolve(preferred: "ru") == .ru)
        #expect(AppLanguage.resolve(preferred: "ru-RU") == .ru)
        #expect(AppLanguage.resolve(preferred: "en-US") == .en)
        #expect(AppLanguage.resolve(preferred: "de-DE") == .en)
        #expect(AppLanguage.resolve(preferred: "uk-UA") == .en)
        #expect(AppLanguage.resolve(preferred: nil) == .en)
    }
}
