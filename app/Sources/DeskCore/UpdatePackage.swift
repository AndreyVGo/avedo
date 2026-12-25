import Foundation

/// Скачанный архив обновления, сохранённый между запусками.
///
/// Sparkle по публичному API не возвращает скачанный архив после перезапуска
/// приложения, а его установка до подтверждения владельца недопустима.
/// Поэтому Avedo скачивает архив сам, хранит его рядом со столом и при
/// нажатии «Обновить и перезапустить» отдаёт Sparkle короткой локальной
/// лентой — Sparkle проверяет EdDSA-подпись и ставит ту же самую версию.
public struct CachedUpdatePackage: Codable, Equatable, Sendable {
    public var shortVersion: String
    public var buildVersion: String
    public var minimumSystemVersion: String?
    public var hardwareRequirements: String?
    public var contentLength: Int64
    public var edSignature: String
    public var archiveName: String
    public var notes: String?

    public init(
        shortVersion: String,
        buildVersion: String,
        minimumSystemVersion: String? = nil,
        hardwareRequirements: String? = nil,
        contentLength: Int64,
        edSignature: String,
        archiveName: String,
        notes: String? = nil
    ) {
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.minimumSystemVersion = minimumSystemVersion
        self.hardwareRequirements = hardwareRequirements
        self.contentLength = contentLength
        self.edSignature = edSignature
        self.archiveName = archiveName
        self.notes = notes
    }
}

/// Локальная лента для установки уже скачанного архива.
///
/// Отдаётся только на время установки; адрес enclosure указывает на файл,
/// который Sparkle скачает с короткоживущего локального сервера.
public enum UpdateAppcastBuilder {
    public static func xml(package: CachedUpdatePackage, enclosureURL: String) -> String {
        var requirements = ""
        if let minimum = package.minimumSystemVersion, !minimum.isEmpty {
            requirements += "      <sparkle:minimumSystemVersion>\(escape(minimum))</sparkle:minimumSystemVersion>\n"
        }
        if let hardware = package.hardwareRequirements, !hardware.isEmpty {
            requirements += "      <sparkle:hardwareRequirements>\(escape(hardware))</sparkle:hardwareRequirements>\n"
        }
        var description = ""
        if let notes = package.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            let safe = notes.replacingOccurrences(of: "]]>", with: "]]&gt;")
            description = "      <description sparkle:format=\"markdown\"><![CDATA[\(safe)]]></description>\n"
        }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        let pubDate = dateFormatter.string(from: Date())
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <title>Avedo</title>
            <link>https://github.com/AndreyVGo/avedo</link>
            <description>Обновление Avedo</description>
            <language>ru</language>
            <item>
              <title>Avedo \(escape(package.shortVersion))</title>
              <pubDate>\(pubDate)</pubDate>
              <sparkle:version>\(escape(package.buildVersion))</sparkle:version>
              <sparkle:shortVersionString>\(escape(package.shortVersion))</sparkle:shortVersionString>
        \(requirements)      <enclosure url="\(escape(enclosureURL))" length="\(package.contentLength)" type="application/octet-stream" sparkle:edSignature="\(escape(package.edSignature))" />
        \(description)    </item>
          </channel>
        </rss>
        """
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
