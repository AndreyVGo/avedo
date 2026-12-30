import Foundation

/// Запущенная сборка приложения: короткая версия и номер сборки.
///
/// Номер сборки нужен там, где короткой версии мало: две сборки `0.4.0/7` и
/// `0.4.0/8` — разные обновления, и заметки одной не относятся к другой.
public struct UpdateBuild: Equatable, Sendable {
    /// `CFBundleShortVersionString`.
    public var shortVersion: String
    /// `CFBundleVersion`.
    public var buildVersion: String

    public init(shortVersion: String, buildVersion: String) {
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
    }

    public init(bundle: Bundle) {
        self.shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        self.buildVersion = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// Версия известна; пустая версия бывает только у служебных сборок.
    public var isKnown: Bool {
        !shortVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Номер сборки записан.
    public var hasBuild: Bool {
        !buildVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Порядок двух сборок приложения.
public enum UpdateVersionOrder: Equatable, Sendable {
    case older
    case same
    case newer
}

/// Сравнение сборок по версии и номеру сборки.
public enum UpdateVersionComparison {
    /// Сравнивает сборку обновления с запущенной сборкой.
    ///
    /// Сначала сравнивается короткая версия (числовое сравнение
    /// `0.4.0` < `0.5.0`), затем — номер сборки: у одной версии `0.4.0/7` и
    /// `0.4.0/8` — разные сборки. Нечисловые номера при равной версии
    /// сравниваются как строки; без номера сборки решает только версия.
    public static func order(
        pendingShortVersion: String,
        pendingBuildVersion: String,
        runningShortVersion: String,
        runningBuildVersion: String
    ) -> UpdateVersionOrder {
        switch pendingShortVersion.compare(runningShortVersion, options: .numeric) {
        case .orderedAscending:
            return .older
        case .orderedDescending:
            return .newer
        case .orderedSame:
            break
        }
        let pending = pendingBuildVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let running = runningBuildVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pendingNumber = Int(pending), let runningNumber = Int(running), pendingNumber != runningNumber {
            return pendingNumber > runningNumber ? .newer : .older
        }
        if pending == running || pending.isEmpty || running.isEmpty {
            return .same
        }
        return pending > running ? .newer : .older
    }
}

/// Что делать с заметками, сохранёнными до установки обновления.
public enum PendingNotesAction: Equatable, Sendable {
    /// Запущена ровно та сборка, для которой сохранены заметки: показать один раз.
    case show(UpdateReleaseNotes)
    /// Заметки устарели, испорчены или не привязаны к сборке: удалить.
    case discard
    /// Заметки относятся к более новой сборке: дождаться её запуска.
    case keep
    /// Сохранённых заметок нет.
    case none
}

/// Что делать со скачанным архивом обновления при запуске.
public enum CachedPackageAction: Equatable, Sendable {
    /// Архив новее запущенной сборки: оставить готовым к установке.
    case keep
    /// Архив уже установлен или устарел: удалить.
    case discard
}

/// Решение о служебных файлах обновления при запуске приложения.
///
/// Заметки показываются и удаляются только после запуска той же сборки, для
/// которой они сохранены; пока запущена старая сборка, сохранённые заметки
/// ждут установки и не считаются показанными.
public enum UpdateLaunchPlanner {
    public static func notesAction(
        pending: UpdateReleaseNotes?,
        running: UpdateBuild
    ) -> PendingNotesAction {
        guard let pending else { return .none }
        let text = pending.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .discard }
        let target = (pending.buildVersion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !pending.version.isEmpty else { return .discard }
        guard running.isKnown, running.hasBuild else { return .keep }
        switch UpdateVersionComparison.order(
            pendingShortVersion: pending.version,
            pendingBuildVersion: target,
            runningShortVersion: running.shortVersion,
            runningBuildVersion: running.buildVersion
        ) {
        case .newer:
            return .keep
        case .same:
            return .show(pending)
        case .older:
            return .discard
        }
    }

    public static func cachedPackageAction(
        _ package: CachedUpdatePackage,
        running: UpdateBuild
    ) -> CachedPackageAction {
        guard running.isKnown else { return .keep }
        let order = UpdateVersionComparison.order(
            pendingShortVersion: package.shortVersion,
            pendingBuildVersion: package.buildVersion,
            runningShortVersion: running.shortVersion,
            runningBuildVersion: running.buildVersion
        )
        return order == .newer ? .keep : .discard
    }
}
