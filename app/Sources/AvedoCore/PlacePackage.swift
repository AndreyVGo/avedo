import Foundation

public struct PlacePackage: Equatable, Sendable {
    public var place: String
    public var id: String?
    public var title: String?
    public var status: String?
    public var onScreen: [String]
    public var allowed: String

    public init(
        place: String,
        id: String? = nil,
        title: String? = nil,
        status: String? = nil,
        onScreen: [String],
        allowed: String
    ) {
        self.place = place
        self.id = id
        self.title = title
        self.status = status
        self.onScreen = onScreen
        self.allowed = allowed
    }

    public var json: String {
        var fields = ["\"place\":\(JSONScalar.string(place))"]
        if let id {
            fields.append("\"id\":\(JSONScalar.string(id))")
        }
        if let title {
            fields.append("\"title\":\(JSONScalar.string(title))")
        }
        if let status {
            fields.append("\"status\":\(JSONScalar.string(status))")
        }
        fields.append("\"onScreen\":\(JSONScalar.array(onScreen))")
        fields.append("\"allowed\":\(JSONScalar.string(allowed))")
        return "{\(fields.joined(separator: ","))}"
    }
}

enum JSONScalar {
    static func string(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let text = String(data: data, encoding: .utf8),
              text.first == "[",
              text.last == "]"
        else {
            return "\"\""
        }
        return String(text.dropFirst().dropLast())
    }

    static func array(_ values: [String]) -> String {
        "[\(values.map(string).joined(separator: ","))]"
    }
}

public enum AgentCopy {
    public static let taskAllowed = "только черновик"
    public static let statisticsAllowed = "показать состояние раздела, наружу не отправлять"
    public static let placeMissing = "Место не выбрано."
    public static let commandMissing = "Команда не выбрана."
    public static let launchFailed = "Не удалось запустить команду."
}
