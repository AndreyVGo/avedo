import Foundation
import Testing
@testable import AvedoCore

struct NotesTextTests {
    @Test func snippetCollapsesWhitespaceAndTruncates() {
        #expect(NotesText.snippet(from: "  Первая   строка\n\nВторая строка  ") == "Первая строка Вторая строка")
        #expect(NotesText.snippet(from: "   \n\t ", limit: 20) == "")
        let long = String(repeating: "а", count: 120)
        let snippet = NotesText.snippet(from: long, limit: 20)
        #expect(snippet.count == 20)
        #expect(snippet.hasSuffix("…"))
        #expect(snippet.hasPrefix(String(repeating: "а", count: 19)))
    }

    @Test func highlightRangesFindCaseInsensitiveAndWhitespaceMatches() {
        let text = "График поставок и График  поставок"
        let ranges = NotesText.highlightRanges(in: text, query: "график поставок")
        #expect(ranges.count == 2)
        #expect(ranges.map { String(text[$0]) } == ["График поставок", "График  поставок"])
        #expect(NotesText.highlightRanges(in: text, query: "   ").isEmpty)
        #expect(NotesText.highlightRanges(in: text, query: "нет такого").isEmpty)
    }

    @Test func listDateShowsTimeYesterdayAndDayMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00:00 UTC
        let locale = Locale(identifier: "ru_RU")
        let today = now.addingTimeInterval(60 * 54) // 08:54 UTC
        let time = NotesText.listDate(today.timeIntervalSince1970, now: now, calendar: calendar, locale: locale)
        #expect(time.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil)
        let yesterday = now.addingTimeInterval(-86_400)
        #expect(!NotesText.listDate(yesterday.timeIntervalSince1970, now: now, calendar: calendar, locale: locale).isEmpty)
        let old = now.addingTimeInterval(-30 * 86_400)
        #expect(!NotesText.listDate(old.timeIntervalSince1970, now: now, calendar: calendar, locale: locale).isEmpty)
        #expect(NotesText.listDate(0, now: now, calendar: calendar, locale: locale) == "")
    }
}
