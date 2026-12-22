import Foundation

public struct MoneyLine: Equatable, Sendable {
    public var value: String
    public var detail: String

    public init(value: String, detail: String) {
        self.value = value
        self.detail = detail
    }
}

public enum Money {
    public static let notCalculated = "не рассчитано"

    public static func parse(_ raw: String) -> Decimal? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        text = text
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: "")
            .replacingOccurrences(of: "\u{202f}", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        guard number >= 0 else { return nil }
        return number
    }

    public static func hoursLine(_ hours: Decimal?) -> MoneyLine {
        guard let hours else {
            return MoneyLine(value: notCalculated, detail: "часы не вписаны")
        }
        return MoneyLine(value: "\(plain(hours)) ч", detail: "вписаны вручную")
    }

    public static func cost(client: Decimal?, hours: Decimal?) -> MoneyLine {
        guard let client else {
            return MoneyLine(value: notCalculated, detail: "нет ставки заказчика")
        }
        guard let hours else {
            return MoneyLine(value: notCalculated, detail: "нет часов за период")
        }
        return MoneyLine(
            value: rub(client * hours),
            detail: "\(plain(hours)) ч × \(rub(client))"
        )
    }

    public static func margin(client: Decimal?, internalRate: Decimal?, hours: Decimal?) -> MoneyLine {
        guard let client, let internalRate, let hours else {
            return MoneyLine(value: notCalculated, detail: "нужны обе ставки и часы")
        }
        return MoneyLine(
            value: rub((client - internalRate) * hours),
            detail: "заказчик минус внутренняя"
        )
    }

    private static let rubFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "RUB"
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    public static func rub(_ value: Decimal) -> String {
        rubFormatter.string(from: value as NSDecimalNumber) ?? notCalculated
    }

    private static func plain(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
    }
}
