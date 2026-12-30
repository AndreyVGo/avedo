import Foundation

/// Общая атомарная запись JSON-файлов слоя AvedoData.
///
/// Формат одинаков для всех хранилищ: ключи отсортированы, отступ `prettyPrinted`,
/// слэши не экранируются, файл заканчивается переводом строки `\n`.
/// Права `0600` выставляются там, где файл содержит служебные или локальные данные.
enum JSONFile {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    static func writeAtomically<T: Encodable>(
        _ value: T,
        to url: URL,
        permissions: Int? = 0o600
    ) throws {
        try writeAtomically(encode(value), to: url, permissions: permissions)
    }

    static func writeAtomically(_ data: Data, to url: URL, permissions: Int? = nil) throws {
        try data.write(to: url, options: .atomic)
        if let permissions {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions],
                ofItemAtPath: url.path
            )
        }
    }
}
