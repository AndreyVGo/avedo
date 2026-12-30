import Foundation

extension AvedoModel {
    public func morningBlocks(now: Date = Date(), calendar: Calendar = .current) -> [MorningBlock] {
        MorningFeed.blocks(cards: cards, now: now, calendar: calendar, sources: morningSources)
    }

    public func openMorning(now: Date = Date(), calendar: Calendar = .current) {
        let day = LocalDay.key(now, calendar: calendar)
        if morningDay == day { return }
        morningDay = day
        readExternalSourcesIfConnected()
    }

    public func refreshMorning(now: Date = Date(), calendar: Calendar = .current) {
        morningDay = LocalDay.key(now, calendar: calendar)
        readExternalSourcesIfConnected()
    }

    private func readExternalSourcesIfConnected() {
        guard morningSources.connectsExternal else { return }
        morningExternalReads += 1
        if let morningSourceReader {
            morningSources = morningSourceReader()
        }
    }
}
