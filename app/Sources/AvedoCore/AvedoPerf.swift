import Foundation

/// Включается только переменной `AVEDO_PERF_LOG=<путь к файлу>`.
/// Нужен для замеров запуска и загрузки разделов без влияния на обычную работу.
public enum AvedoPerf {
    private static let fileURL: URL? = {
        guard let path = ProcessInfo.processInfo.environment["AVEDO_PERF_LOG"], !path.isEmpty else {
            return nil
        }
        FileManager.default.createFile(atPath: path, contents: nil)
        return URL(fileURLWithPath: path)
    }()
    private static let start = ProcessInfo.processInfo.systemUptime
    private static let queue = DispatchQueue(label: "ru.desk.perf")
    private static let lock = NSLock()

    public static var enabled: Bool { fileURL != nil }

    public static func mark(_ event: String) {
        guard let url = fileURL else { return }
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        let line = String(format: "%.1fms %@\n", elapsed, event)
        queue.async {
            lock.lock()
            defer { lock.unlock() }
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        }
    }
}
