import DeskCore
import SwiftUI

@MainActor
enum WindowCounts {
    static let analyticsSummaryRows = 4
    static let analyticsRateRows = 4
    static let analyticsEpicRows = 1
    static let analyticsRows = analyticsSummaryRows + analyticsRateRows + analyticsEpicRows
    static let setupTodayRows = 4

    static func color(_ section: DeskCore.Section) -> Color {
        switch section {
        case .today: Color(nsColor: .systemBlue)
        case .tasks: Color(nsColor: .systemGreen)
        case .contracts: Color(nsColor: .systemBrown)
        case .companies: Color(nsColor: .systemPink)
        case .people: Color(nsColor: .systemTeal)
        case .analytics: Color(nsColor: .systemOrange)
        case .setup: Color(nsColor: .systemGray)
        case .calendar: Color(nsColor: .systemRed)
        case .mail: Color(nsColor: .systemIndigo)
        case .notes: Color(nsColor: .systemMint)
        case .artifacts: Color(nsColor: .systemPurple)
        }
    }

    static func header(_ model: DeskModel) -> Int {
        switch model.place.section {
        case .today:
            var count = 0
            if model.showManage { count += model.todayDecisions(in: .manage).count }
            if model.showProject { count += model.todayCards().count }
            if model.showMoneySection { count += model.todayDecisions(in: .money).count }
            return count
        case .tasks:
            switch model.place.taskLayout {
            case .board:
                return boardCards(model)
            case .matrix:
                return (1 ... 4).reduce(0) { $0 + model.matrixCards(in: $1).count }
            case .tree:
                return model.treeRows().count
            }
        case .contracts, .companies, .people, .analytics, .setup:
            return sectionTotal(model, model.place.section)
        case .calendar:
            if case .connected(let day) = model.calendarLink {
                return day.events.count
            }
            return 0
        case .mail:
            if case .connected(let picture) = model.mailLink {
                return picture.letters.count
            }
            return 0
        case .notes:
            if case .connected(let picture) = model.notesLink {
                return picture.notes.count
            }
            return 0
        case .artifacts:
            return model.artifactSpace.allCount
        }
    }

    static func phrase(_ count: Int) -> String {
        Plural.objects(count)
    }

    private static func sectionTotal(_ model: DeskModel, _ section: DeskCore.Section) -> Int {
        switch section {
        case .contracts: return model.contracts.count
        case .companies: return model.companies.count
        case .people: return model.people.count
        case .analytics: return analyticsRows
        case .setup: return setupRows(model)
        default: return 0
        }
    }

    private static func boardCards(_ model: DeskModel) -> Int {
        model.visibleColumns.reduce(0) { $0 + model.boardCards(in: $1).count }
    }

    private static func setupRows(_ model: DeskModel) -> Int {
        EmbeddingProvider.allCases.count + model.commands.count + setupTodayRows
    }
}
