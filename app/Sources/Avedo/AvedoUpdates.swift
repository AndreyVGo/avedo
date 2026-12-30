import AppKit
import Combine
import AvedoCore
import AvedoData
import Foundation
import Sparkle

/// Состояние и действия автообновления Avedo.
///
/// В режиме автообновления Sparkle сам раз в 24 часа проверяет боевую ленту,
/// тихо скачивает архив и готовит установку: обновление ставится при выходе из
/// Avedo, без модальных окон, кнопки в шапке и перезапуска посреди работы.
/// В ручном режиме проверка, загрузка и установка идут по кнопкам: Avedo
/// скачивает архив, хранит его между запусками и отдаёт Sparkle короткой
/// локальной лентой только после нажатия «Обновить и перезапустить».
/// В `--render-dir` и при `AVEDO_UPDATE_DISABLED` обновление выключено.
@MainActor
final class AvedoUpdater: NSObject, ObservableObject {
    static let checkInterval: TimeInterval = 24 * 60 * 60

    @Published private(set) var phase: UpdatePhase = .idle
    @Published private(set) var lastCheckDate: Date?
    @Published private(set) var notes: UpdateReleaseNotes?
    @Published var showsReleaseNotes = false
    @Published private(set) var notice: String?
    @Published var showsNotice = false

    /// Автообновление: тихая проверка, фоновая загрузка и установка при выходе.
    /// Выключено — проверка, загрузка и установка только по кнопкам.
    @Published var automaticUpdates: Bool {
        didSet {
            guard automaticUpdates != oldValue else { return }
            preferences.automaticUpdates = automaticUpdates
            applyAutomaticMode()
        }
    }

    let isEnabled: Bool
    /// Запущенная сборка: короткая версия и номер сборки.
    let runningBuild: UpdateBuild

    /// Версия запущенной сборки для интерфейса.
    var version: String { runningBuild.shortVersion }
    /// Номер запущенной сборки для интерфейса.
    var buildVersion: String { runningBuild.buildVersion }

    private let preferences: UpdatePreferences
    private let notesStore: PendingUpdateNotesStore
    private let packageStore: PendingUpdatePackageStore
    private var updater: SPUUpdater?
    private var driver: AvedoUpdateUserDriver?
    private var item: SUAppcastItem?
    private var cached: CachedUpdatePackage?
    private var pendingChoice: ((SPUUserUpdateChoice) -> Void)?
    private var pendingInstall: ((SPUUserUpdateChoice) -> Void)?
    private var cancelCheck: (() -> Void)?
    private var cancelDownload: (() -> Void)?
    private var downloader: UpdateDownloader?
    private var downloadCancelled = false
    private var fileServer: UpdateFileServer?
    private var localFeedURL: URL?
    private var installFromCache = false
    private var installRetries = 0
    private var localFeedGeneration = 0
    private var started = false
    private var manualCheck = false
    private var ignoreNextError = false
    private var ignoreNextDismiss = false

    init(
        enabled: Bool = UpdateAvailability.isEnabled(),
        preferences: UpdatePreferences = UpdatePreferences(),
        notesStore: PendingUpdateNotesStore = AvedoUpdater.defaultNotesStore(),
        packageStore: PendingUpdatePackageStore = AvedoUpdater.defaultPackageStore(),
        runningBuild: UpdateBuild = UpdateBuild(bundle: .main)
    ) {
        self.isEnabled = enabled
        self.preferences = preferences
        self.notesStore = notesStore
        self.packageStore = packageStore
        self.runningBuild = runningBuild
        self.automaticUpdates = preferences.automaticUpdates
        super.init()
        reconcileLaunchState()
        if isEnabled, let cached {
            phase = .ready(version: cached.shortVersion)
        }
    }

    /// Служебный экземпляр для снимков окна и проверок: ничего не запускает.
    static func disabled() -> AvedoUpdater {
        AvedoUpdater(enabled: false)
    }

    nonisolated static func updatesDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("updates", isDirectory: true)
    }

    nonisolated static func defaultNotesStore() -> PendingUpdateNotesStore {
        PendingUpdateNotesStore(fileURL: updatesDirectory().appendingPathComponent(PendingUpdateNotesStore.fileName))
    }

    nonisolated static func defaultPackageStore() -> PendingUpdatePackageStore {
        PendingUpdatePackageStore(directory: updatesDirectory())
    }

    /// Привести служебные файлы обновления к запущенной сборке.
    ///
    /// Архив, который не новее запущенной сборки, уже установлен и больше не
    /// нужен. Заметки показываются только после запуска той сборки, для
    /// которой они сохранены: пока запущена старая сборка, они ждут установки
    /// и не считаются показанными. Отметка показанных и удаление файла
    /// заметок делаются только вместе с показом окна.
    private func reconcileLaunchState() {
        if let stored = packageStore.load() {
            switch UpdateLaunchPlanner.cachedPackageAction(stored.package, running: runningBuild) {
            case .keep:
                // Проверочный запуск ничего не удаляет и не готовит.
                guard isEnabled else { break }
                if automaticUpdates {
                    // Ручной архив нужен только ручному режиму: при автообновлении
                    // Sparkle скачивает и готовит установку при выходе сам.
                    packageStore.clear()
                } else {
                    cached = stored.package
                }
            case .discard:
                packageStore.clear()
            }
        }
        switch UpdateLaunchPlanner.notesAction(pending: notesStore.load(), running: runningBuild) {
        case .show(let pending):
            guard isEnabled else { return }
            let build = pending.buildVersion ?? ""
            if preferences.shouldPresentNotes(for: pending.version, build: build) {
                notes = pending
                showsReleaseNotes = true
                preferences.markNotesPresented(for: pending.version, build: build)
            }
            notesStore.clear()
        case .discard:
            notesStore.clear()
        case .keep, .none:
            break
        }
    }

    // MARK: - Запуск и проверка

    func start() {
        guard isEnabled, !started else { return }
        started = true
        let driver = AvedoUpdateUserDriver(owner: self)
        let updater = SPUUpdater(
            hostBundle: .main,
            applicationBundle: .main,
            userDriver: driver,
            delegate: self
        )
        self.driver = driver
        self.updater = updater
        updater.updateCheckInterval = Self.checkInterval
        updater.automaticallyChecksForUpdates = automaticUpdates
        // В автообновлении Sparkle скачивает архив и готовит установку
        // при выходе; в ручном режиме архив скачивает само Avedo.
        updater.automaticallyDownloadsUpdates = automaticUpdates
        do {
            try updater.start()
        } catch {
            phase = cached == nil ? .failed(message: error.localizedDescription) : .ready(version: cached?.shortVersion ?? "")
        }
        lastCheckDate = updater.lastUpdateCheckDate
    }

    /// Проверка из меню, из настроек и по расписанию.
    ///
    /// В автообновлении даже явная проверка тихая: Sparkle сам скачивает
    /// архив и готовит установку при выходе.
    func checkForUpdates() {
        guard isEnabled else { return }
        if !started {
            start()
        }
        guard let updater, updater.canCheckForUpdates, !phase.isBusy else { return }
        manualCheck = true
        ignoreNextError = false
        ignoreNextDismiss = false
        phase = .checking
        if automaticUpdates {
            updater.checkForUpdatesInBackground()
        } else {
            updater.checkForUpdates()
        }
    }

    /// Возврат в приложение: фоновая проверка, если прошли сутки.
    func appDidBecomeActive() {
        guard isEnabled, automaticUpdates, let updater, updater.canCheckForUpdates else { return }
        switch phase {
        case .idle, .upToDate, .failed:
            break
        case .checking, .available, .downloading, .preparing, .ready, .installOnQuit, .installing:
            return
        }
        guard let last = updater.lastUpdateCheckDate,
              Date().timeIntervalSince(last) >= Self.checkInterval else { return }
        phase = .checking
        updater.checkForUpdatesInBackground()
    }

    /// Кнопка ручного режима: скачать доступное обновление или установить готовое.
    func performPrimaryAction() {
        switch UpdatePresentation.manualAction(automaticUpdates: automaticUpdates, phase: phase) {
        case .download:
            beginDownload()
        case .install:
            installReady()
        case .none:
            break
        }
    }

    /// Установка готового обновления из ручного режима.
    ///
    /// Обычно это свой скачанный архив; если Sparkle уже подготовил установку
    /// (например, до выключения автообновления), достаточно подтвердить её.
    private func installReady() {
        if cached != nil {
            installCached()
        } else if let choice = pendingChoice {
            pendingChoice = nil
            phase = .installing(version: phase.version ?? "")
            choice(.install)
        } else {
            fail(UpdateFailure.missingArchive)
        }
    }

    /// Режим обновления сменился тумблером.
    private func applyAutomaticMode() {
        updater?.automaticallyChecksForUpdates = automaticUpdates
        updater?.automaticallyDownloadsUpdates = automaticUpdates
        guard automaticUpdates else {
            // Уже подготовленная Sparkle установка при выходе остаётся в силе:
            // отменить её нельзя, а тумблер действует на следующие проверки.
            return
        }
        if cached != nil {
            packageStore.clear()
            cached = nil
        }
        // Установка уже подготовлена — новая проверка не нужна.
        if phase.isReadyOnQuit { return }
        switch phase {
        case .ready, .available:
            phase = .idle
        case .idle, .checking, .downloading, .preparing, .installOnQuit, .installing, .upToDate, .failed:
            break
        }
        if isEnabled, let updater, updater.canCheckForUpdates, !phase.isBusy {
            phase = .checking
            updater.checkForUpdatesInBackground()
        }
    }

    /// Отмена проверки, загрузки или ожидания установки.
    func cancel() {
        guard phase.canCancel else { return }
        manualCheck = false
        installRetries = 0
        switch phase {
        case .checking:
            ignoreNextError = true
            ignoreNextDismiss = true
            cancelCheck?()
            cancelCheck = nil
            stopLocalFeed()
            phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
        case .downloading:
            if installFromCache {
                pendingChoice?(.dismiss)
                pendingChoice = nil
                stopLocalFeed()
                phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
            } else {
                downloadCancelled = true
                ignoreNextDismiss = true
                downloader?.cancel()
                downloader = nil
                pendingChoice?(.dismiss)
                pendingChoice = nil
                phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
            }
        case .available:
            ignoreNextDismiss = true
            pendingChoice?(.dismiss)
            pendingChoice = nil
            phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
        case .ready:
            phase = .idle
        default:
            break
        }
    }

    func dismissNotice() {
        showsNotice = false
        notice = nil
    }

    func dismissReleaseNotes() {
        showsReleaseNotes = false
    }

    // MARK: - Состояние для интерфейса

    var canCheckForUpdates: Bool {
        isEnabled && (updater?.canCheckForUpdates ?? false) && !phase.isBusy
    }

    /// Шапка окна показывает кнопку обновления только в ручном режиме.
    var showsHeaderControl: Bool {
        UpdatePresentation.showsHeaderControl(automaticUpdates: automaticUpdates, phase: phase)
    }

    /// «Настройки → О Avedo» показывают кнопки только в ручном режиме.
    var showsManualInstallControls: Bool {
        UpdatePresentation.showsManualInstallControls(automaticUpdates: automaticUpdates, phase: phase)
    }

    /// Готовое обновление установится при выходе без кнопок.
    var installsOnQuit: Bool {
        UpdatePresentation.installsOnQuit(automaticUpdates: automaticUpdates, phase: phase)
    }

    var statusText: String {
        switch phase {
        case .idle:
            guard let lastCheckDate else {
                return deskLocalized("Проверка ещё не выполнялась")
            }
            return String(
                format: deskLocalized("Последняя проверка: %@"),
                lastCheckDate.formatted(date: .abbreviated, time: .shortened)
            )
        case .checking:
            return deskLocalized("Проверяю обновления…")
        case .available(let version):
            return String(format: deskLocalized("Доступно обновление %@"), version)
        case .downloading:
            return deskLocalized("Загружаю обновление…")
        case .preparing:
            return deskLocalized("Готовлю обновление…")
        case .ready(let version):
            return String(format: deskLocalized("Обновление %@ готово"), version)
        case .installOnQuit(let version):
            return String(format: deskLocalized("Обновление %@ готово · установится при выходе"), version)
        case .installing:
            return deskLocalized("Устанавливаю обновление…")
        case .upToDate:
            return deskLocalized("Обновлений нет")
        case .failed(let message):
            return message
        }
    }

    // MARK: - Загрузка архива

    private func beginDownload() {
        guard let item, let choice = pendingChoice else { return }
        guard let url = item.fileURL,
              let signature = edSignature(of: item),
              !signature.isEmpty else {
            choice(.dismiss)
            pendingChoice = nil
            fail(UpdateFailure.noSignature)
            return
        }
        let shortVersion = item.displayVersionString
        let package = CachedUpdatePackage(
            shortVersion: shortVersion,
            buildVersion: item.versionString,
            minimumSystemVersion: item.minimumSystemVersion,
            hardwareRequirements: item.hardwareRequirements.contains("arm64") ? "arm64" : nil,
            contentLength: Int64(clamping: item.contentLength),
            edSignature: signature,
            archiveName: "update-\(safeName(shortVersion))-\(safeName(item.versionString)).zip",
            notes: item.itemDescription
        )
        downloadCancelled = false
        phase = .downloading(
            version: shortVersion,
            received: 0,
            expected: item.contentLength > 0 ? Int64(clamping: item.contentLength) : nil
        )
        let downloader = UpdateDownloader()
        self.downloader = downloader
        downloader.start(
            url: url,
            progress: { [weak self] received, expected in
                Task { @MainActor in
                    self?.applyDownloadProgress(received: received, expected: expected)
                }
            },
            completion: { [weak self] result in
                Task { @MainActor in
                    self?.finishDownload(result, package: package)
                }
            }
        )
        _ = choice
    }

    private func applyDownloadProgress(received: Int64, expected: Int64) {
        guard case .downloading(let version, _, let knownExpected) = phase else { return }
        phase = .downloading(
            version: version,
            received: received,
            expected: expected > 0 ? expected : knownExpected
        )
    }

    private func finishDownload(_ result: Result<URL, Error>, package: CachedUpdatePackage) {
        guard !downloadCancelled else {
            if case .success(let url) = result {
                try? FileManager.default.removeItem(at: url)
            }
            return
        }
        downloader = nil
        pendingChoice?(.dismiss)
        pendingChoice = nil
        switch result {
        case .success(let fileURL):
            var stored = package
            if let size = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber {
                stored.contentLength = size.int64Value
            }
            do {
                try packageStore.save(stored, archiveAt: fileURL)
                try? FileManager.default.removeItem(at: fileURL)
                cached = stored
                manualCheck = false
                phase = .ready(version: stored.shortVersion)
            } catch {
                try? FileManager.default.removeItem(at: fileURL)
                fail(error)
            }
        case .failure(let error):
            fail(error)
        }
    }

    private func edSignature(of item: SUAppcastItem) -> String? {
        guard let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any] else { return nil }
        return enclosure["sparkle:edSignature"] as? String
    }

    private func safeName(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        return String(value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
    }

    // MARK: - Установка из скачанного архива

    private func installCached() {
        guard let cached, let stored = packageStore.load(), stored.package == cached else {
            packageStore.clear()
            self.cached = nil
            fail(UpdateFailure.missingArchive)
            return
        }
        guard let updater else { return }
        if !updater.canCheckForUpdates, installRetries < 20 {
            installRetries += 1
            phase = .ready(version: cached.shortVersion)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.cached != nil, self.phase.isUpdateAvailable else { return }
                self.installCached()
            }
            return
        }
        installRetries = 0
        guard updater.canCheckForUpdates else {
            fail(UpdateFailure.updaterBusy)
            return
        }
        installFromCache = true
        phase = .checking
        localFeedGeneration += 1
        let generation = localFeedGeneration
        let server = UpdateFileServer()
        fileServer = server
        server.start { [weak self] result in
            Task { @MainActor in
                guard let self, self.localFeedGeneration == generation else { return }
                switch result {
                case .success(let port):
                    self.serveCachedPackage(cached, archiveURL: stored.archiveURL, port: port, updater: updater)
                case .failure(let error):
                    self.stopLocalFeed()
                    self.fail(error)
                }
            }
        }
    }

    private func serveCachedPackage(
        _ package: CachedUpdatePackage,
        archiveURL: URL,
        port: UInt16,
        updater: SPUUpdater
    ) {
        guard let archive = try? Data(contentsOf: archiveURL),
              let fileServer else {
            stopLocalFeed()
            packageStore.clear()
            cached = nil
            fail(UpdateFailure.missingArchive)
            return
        }
        let token = UUID().uuidString
        let archivePath = "/\(token)/\(package.archiveName)"
        let feedPath = "/\(token)/appcast.xml"
        let feedString = "http://127.0.0.1:\(port)\(feedPath)"
        let appcast = UpdateAppcastBuilder.xml(
            package: package,
            enclosureURL: "http://127.0.0.1:\(port)\(archivePath)"
        )
        fileServer.serve([
            feedPath: UpdateFileServer.File(
                data: Data(appcast.utf8),
                contentType: "application/xml; charset=utf-8"
            ),
            archivePath: UpdateFileServer.File(
                data: archive,
                contentType: "application/octet-stream"
            ),
        ])
        localFeedURL = URL(string: feedString)
        updater.checkForUpdates()
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.installFromCache, case .checking = self.phase else { return }
            self.stopLocalFeed()
            self.fail(UpdateFailure.updaterBusy)
        }
    }

    private func stopLocalFeed() {
        localFeedGeneration += 1
        fileServer?.stop()
        fileServer = nil
        localFeedURL = nil
        installFromCache = false
    }

    // MARK: - Заметки о выпуске

    /// Сохранить заметки до установки вместе с номером сборки: окно
    /// «Что изменилось» покажется только после запуска этой сборки.
    private func rememberNotes(_ item: SUAppcastItem, text: String?) {
        rememberNotes(version: item.displayVersionString, build: item.versionString, text: text)
    }

    private func rememberNotes(version: String, build: String, text: String?) {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let buildVersion = build.trimmingCharacters(in: .whitespacesAndNewlines)
        try? notesStore.save(UpdateReleaseNotes(
            version: version,
            text: text,
            buildVersion: buildVersion.isEmpty ? nil : buildVersion
        ))
    }

    /// Sparkle подготовил установку при выходе: сохранить заметки для
    /// следующего запуска новой сборки и показать спокойное состояние.
    ///
    /// Сама установка идёт при завершении Avedo, без окна, кнопки в шапке
    /// и перезапуска посреди работы; заметки до этого момента не показываются.
    func installOnQuitScheduled(version: String, build: String, notes: String?) {
        guard isEnabled, automaticUpdates else { return }
        rememberNotes(version: version, build: build, text: notes)
        phase = .installOnQuit(version: version)
    }

    // MARK: - Обратные вызовы Sparkle

    func userInitiatedCheckStarted(cancellation: @escaping () -> Void) {
        cancelCheck = cancellation
        if phase != .checking {
            phase = .checking
        }
    }

    func updateFound(
        item: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        self.item = item
        cancelCheck = nil
        ignoreNextError = false
        ignoreNextDismiss = false
        if automaticUpdates && !installFromCache {
            // В автообновлении окна и кнопки не нужны: Sparkle скачивает
            // и готовит установку при выходе сам. Если установка уже готова,
            // отказ сохраняет её до завершения приложения.
            let prepared = state.stage == .installing
            let version = item.displayVersionString
            reply(.dismiss)
            if prepared {
                installOnQuitScheduled(
                    version: version,
                    build: item.versionString,
                    notes: item.itemDescription
                )
            }
            return
        }
        rememberNotes(item, text: item.itemDescription)
        if installFromCache {
            pendingChoice = reply
            phase = .downloading(
                version: item.displayVersionString,
                received: 0,
                expected: item.contentLength > 0 ? Int64(clamping: item.contentLength) : nil
            )
            reply(.install)
            return
        }
        if state.stage == .installing {
            // Sparkle уже подготовил установку: владельцу остаётся её подтвердить.
            pendingChoice = reply
            phase = .ready(version: item.displayVersionString)
            return
        }
        if let cached,
           cached.shortVersion == item.displayVersionString,
           cached.buildVersion == item.versionString {
            pendingChoice = reply
            pendingChoice?(.dismiss)
            pendingChoice = nil
            phase = .ready(version: cached.shortVersion)
            return
        }
        if item.isInformationOnlyUpdate {
            pendingChoice = reply
            phase = .available(version: item.displayVersionString)
            return
        }
        pendingChoice = reply
        phase = .available(version: item.displayVersionString)
    }

    func releaseNotesDownloaded(_ data: SPUDownloadData) {
        guard let item else { return }
        let text = String(data: data.data, encoding: .utf8)
            ?? String(data: data.data, encoding: .isoLatin1)
        rememberNotes(item, text: text)
    }

    func downloadInitiated(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        let version = item?.displayVersionString ?? phase.version ?? ""
        phase = .downloading(
            version: version,
            received: 0,
            expected: item.map { $0.contentLength > 0 ? Int64(clamping: $0.contentLength) : nil } ?? nil
        )
    }

    func downloadProgress(received: Int64, expected: Int64?) {
        guard case .downloading(let version, let current, let knownExpected) = phase else { return }
        phase = .downloading(
            version: version,
            received: current + received,
            expected: knownExpected ?? expected
        )
    }

    func extractionStarted() {
        cancelDownload = nil
        phase = .preparing(version: phase.version ?? item?.displayVersionString ?? "", progress: nil)
    }

    func extractionProgress(_ progress: Double) {
        guard case .preparing(let version, _) = phase else { return }
        phase = .preparing(version: version, progress: min(max(progress, 0), 1))
    }

    func readyToInstall(reply: @escaping (SPUUserUpdateChoice) -> Void) {
        cancelDownload = nil
        pendingInstall = reply
        if installFromCache {
            if let package = cached, let notes = package.notes, !notes.isEmpty {
                try? notesStore.save(UpdateReleaseNotes(
                    version: package.shortVersion,
                    text: notes,
                    buildVersion: package.buildVersion
                ))
            }
            phase = .installing(version: cached?.shortVersion ?? item?.displayVersionString ?? "")
            reply(.install)
            stopLocalFeed()
            return
        }
        phase = .ready(version: item?.displayVersionString ?? phase.version ?? "")
    }

    func installingStarted(version: String?) {
        pendingChoice = nil
        pendingInstall = nil
        phase = .installing(version: version ?? item?.displayVersionString ?? "")
    }

    func updateNotFound(error: Error) {
        cancelCheck = nil
        lastCheckDate = Date()
        if ignoreNextError {
            ignoreNextError = false
            phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
            return
        }
        if installFromCache {
            stopLocalFeed()
            packageStore.clear()
            cached = nil
            fail(UpdateFailure.missingArchive)
            return
        }
        let nsError = error as NSError
        if nsError.domain == SUSparkleErrorDomain, nsError.code == SUError.noUpdateError.rawValue {
            phase = cached == nil ? .upToDate : .ready(version: cached?.shortVersion ?? "")
            if manualCheck {
                presentNotice(deskLocalized("Обновлений нет"))
            }
        } else if let message = noUpdateMessage(error: nsError) {
            phase = cached == nil ? .upToDate : .ready(version: cached?.shortVersion ?? "")
            if manualCheck {
                presentNotice(message)
            }
        } else {
            fail(error)
        }
        manualCheck = false
    }

    func updaterFailed(_ error: Error) {
        cancelCheck = nil
        cancelDownload = nil
        if ignoreNextError {
            ignoreNextError = false
            phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
            return
        }
        let failedLocalInstall = installFromCache
        stopLocalFeed()
        if failedLocalInstall, AvedoUpdater.isBrokenArchiveError(error) {
            packageStore.clear()
            cached = nil
        }
        fail(error)
        manualCheck = false
    }

    private static func isBrokenArchiveError(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == SUSparkleErrorDomain else { return false }
        return nsError.code == SUError.unarchivingError.rawValue
            || nsError.code == SUError.signatureError.rawValue
            || nsError.code == SUError.validationError.rawValue
    }

    func installationDismissed() {
        if ignoreNextDismiss {
            ignoreNextDismiss = false
            return
        }
        // Подготовленная установка при выходе остаётся в силе.
        if phase.isReadyOnQuit {
            pendingChoice = nil
            pendingInstall = nil
            return
        }
        cancelCheck = nil
        cancelDownload = nil
        pendingChoice = nil
        pendingInstall = nil
        ignoreNextError = false
        stopLocalFeed()
        if case .installing = phase {
            phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
            return
        }
        phase = cached == nil ? .idle : .ready(version: cached?.shortVersion ?? "")
    }

    func installedAndRelaunched(_ relaunched: Bool) {
        packageStore.clear()
        cached = nil
        stopLocalFeed()
        phase = .idle
    }

    private func fail(_ error: Error) {
        let message = error.localizedDescription
        let wasActive = phase.isActive
        // Установка уже подготовлена к выходу: ошибка новой проверки её не отменяет.
        if phase.isReadyOnQuit {
            if manualCheck {
                presentNotice(message)
            }
            return
        }
        if let cached, !automaticUpdates {
            phase = .ready(version: cached.shortVersion)
        } else {
            phase = .failed(message: message)
        }
        // Автообновление идёт тихо: ошибка видна в состоянии, без окна.
        if manualCheck || (wasActive && !automaticUpdates) {
            presentNotice(message)
        }
    }

    private func presentNotice(_ message: String) {
        notice = message
        showsNotice = true
    }

    /// Причина, по которой обновление не подходит этому Mac.
    private func noUpdateMessage(error: NSError) -> String? {
        guard let raw = error.userInfo[SPUNoUpdateFoundReasonKey] else { return nil }
        let reason: Int32
        if let number = raw as? NSNumber {
            reason = number.int32Value
        } else if let value = raw as? Int32 {
            reason = value
        } else {
            return nil
        }
        switch reason {
        case SPUNoUpdateFoundReason.onLatestVersion.rawValue,
             SPUNoUpdateFoundReason.onNewerThanLatestVersion.rawValue:
            return deskLocalized("Обновлений нет")
        case SPUNoUpdateFoundReason.systemIsTooOld.rawValue,
             SPUNoUpdateFoundReason.systemIsTooNew.rawValue,
             SPUNoUpdateFoundReason.hardwareDoesNotSupportARM64.rawValue:
            return deskLocalized("Обновление не подходит для этого Mac")
        default:
            return nil
        }
    }
}

// MARK: - SPUUpdaterDelegate

extension AvedoUpdater: SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        installFromCache ? localFeedURL?.absoluteString : nil
    }

    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool {
        true
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        rememberNotes(item, text: item.itemDescription)
    }

    /// Sparkle подготовил тихую установку при выходе.
    ///
    /// Ответ `false` оставляет установку за Sparkle: приложение завершится
    /// обычным порядком, обновление встанет после выхода и само не
    /// перезапустится. Подтверждать установку окном не нужно.
    func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        installOnQuitScheduled(
            version: item.displayVersionString,
            build: item.versionString,
            notes: item.itemDescription
        )
        return false
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        lastCheckDate = updater.lastUpdateCheckDate ?? Date()
        guard error == nil else { return }
        manualCheck = false
        // Автоматический драйвер Sparkle не сообщает об отсутствии обновления,
        // поэтому тихая проверка закрывает своё состояние сама.
        if case .checking = phase, !installFromCache {
            phase = cached == nil ? .upToDate : .ready(version: cached?.shortVersion ?? "")
        }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        stopLocalFeed()
        fail(error)
    }
}

private enum UpdateFailure: LocalizedError {
    case noSignature
    case missingArchive
    case updaterBusy

    var errorDescription: String? {
        switch self {
        case .noSignature:
            return deskLocalized("В обновлении нет подписи EdDSA")
        case .missingArchive:
            return deskLocalized("Скачанный архив обновления не найден")
        case .updaterBusy:
            return deskLocalized("Обновление уже проверяется")
        }
    }
}
