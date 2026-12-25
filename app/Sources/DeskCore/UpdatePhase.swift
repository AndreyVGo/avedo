import Foundation

/// Состояние проверки обновления, которое показывает интерфейс.
///
/// Сама проверка идёт через Sparkle в слое приложения; эта модель только
/// описывает наблюдаемое состояние: что делать кнопке, идёт ли прогресс,
/// можно ли отменить действие.
public enum UpdatePhase: Equatable, Sendable {
    case idle
    case checking
    case available(version: String)
    case downloading(version: String, received: Int64, expected: Int64?)
    case preparing(version: String, progress: Double?)
    case ready(version: String)
    /// Обновление подготовлено Sparkle и установится при выходе из Avedo.
    case installOnQuit(version: String)
    case installing(version: String)
    case upToDate
    case failed(message: String)

    /// Версия, к которой относится состояние.
    public var version: String? {
        switch self {
        case .available(let version),
             .downloading(let version, _, _),
             .preparing(let version, _),
             .ready(let version),
             .installOnQuit(let version),
             .installing(let version):
            return version
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }

    /// Есть обновление, которое можно загрузить или установить.
    public var isUpdateAvailable: Bool {
        switch self {
        case .available, .ready:
            return true
        case .idle, .checking, .downloading, .preparing, .installOnQuit, .installing, .upToDate, .failed:
            return false
        }
    }

    /// Обновление готово и установится при выходе без действий владельца.
    public var isReadyOnQuit: Bool {
        if case .installOnQuit = self { return true }
        return false
    }

    /// Идёт проверка, загрузка или установка.
    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .preparing, .installing:
            return true
        case .idle, .available, .ready, .installOnQuit, .upToDate, .failed:
            return false
        }
    }

    /// Интерфейс показывает прогресс и отмену.
    public var isActive: Bool {
        isBusy || isUpdateAvailable
    }

    /// Действие можно отменить: проверку, загрузку или ожидание установки.
    /// После начала распаковки Sparkle отмену не поддерживает, а установку
    /// при выходе отменять нечего — её готовит Sparkle.
    public var canCancel: Bool {
        switch self {
        case .checking, .downloading, .available, .ready:
            return true
        case .idle, .preparing, .installOnQuit, .installing, .upToDate, .failed:
            return false
        }
    }

    /// Доля загруженного, если известен размер архива.
    public var downloadProgress: Double? {
        guard case .downloading(_, let received, let expected) = self,
              let expected, expected > 0 else { return nil }
        return min(max(Double(received) / Double(expected), 0), 1)
    }
}
