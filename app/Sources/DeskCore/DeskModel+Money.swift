import Foundation

extension DeskModel {
    public var hoursLine: MoneyLine { moneyDerived().hoursLine }

    public var costLine: MoneyLine { moneyDerived().costLine }

    public var marginLine: MoneyLine { moneyDerived().marginLine }

    public func applyMoney() {
        hours = hoursDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        clientRate = clientDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        internalRate = internalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }
}
