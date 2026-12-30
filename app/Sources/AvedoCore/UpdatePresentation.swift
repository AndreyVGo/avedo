import Foundation

/// Действие ручного режима обновления.
///
/// В ручном режиме владелец сам нажимает «Обновить» и «Обновить и
/// перезапустить». В режиме автообновления обновление ставится при выходе,
/// поэтому нажимать нечего.
public enum UpdateManualAction: Equatable, Sendable {
    /// Скачать найденное обновление.
    case download
    /// Установить готовое обновление и перезапустить Avedo.
    case install
    /// Действия нет.
    case none
}

/// Как режим обновления и его состояние видны в окне.
///
/// Правила чистые и общие для шапки окна, «Настройки → О Avedo» и тестов:
/// автообновление не показывает кнопок и ставит готовую версию при выходе,
/// ручной режим оставляет проверку, загрузку и установку владельцу.
public enum UpdatePresentation {
    /// Кнопка «Обновить» в шапке окна.
    ///
    /// В автообновлении шапка молчит: обновление идёт в фоне и ставится при
    /// выходе, поэтому кнопки и прогресса там нет.
    public static func showsHeaderControl(automaticUpdates: Bool, phase: UpdatePhase) -> Bool {
        !automaticUpdates && phase.isActive
    }

    /// Кнопки загрузки и установки в «Настройки → О Avedo».
    public static func showsManualInstallControls(automaticUpdates: Bool, phase: UpdatePhase) -> Bool {
        manualAction(automaticUpdates: automaticUpdates, phase: phase) != .none
    }

    /// Что делает кнопка ручного режима для текущего состояния.
    public static func manualAction(automaticUpdates: Bool, phase: UpdatePhase) -> UpdateManualAction {
        guard !automaticUpdates else { return .none }
        switch phase {
        case .available:
            return .download
        case .ready:
            return .install
        case .idle, .checking, .downloading, .preparing, .installOnQuit, .installing, .upToDate, .failed:
            return .none
        }
    }

    /// Обновление подготовлено и установится при выходе без действий владельца.
    public static func installsOnQuit(automaticUpdates: Bool, phase: UpdatePhase) -> Bool {
        automaticUpdates && phase.isReadyOnQuit
    }
}
