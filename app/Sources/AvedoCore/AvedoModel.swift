import Combine
import Foundation

struct MailSearchKey: Hashable {
    let needle: String
    let scope: MailFilter.Scope
    let version: Int
}

enum MailSearchCache {
    static let limit = 8
}

enum MailPickerCache {
    static let limit = 8
}

struct MailPictureCacheKey: Hashable {
    let mailboxID: String?
}

struct MailPictureCacheEntry {
    let picture: MailPicture
    let loadedAt: Date
}

struct MailPickerQueryKey: Hashable {
    let needle: String
    let version: Int
}

struct MailIndexMailboxKey: Hashable {
    let mailboxID: String
    let messageID: String
}

struct MailIndexRecord {
    let id: String
    let entry: MailIndexEntry
}

struct MailPickerEntry {
    let id: String
    let subjectLower: String
    let senderLower: String
    let link: TaskLetterLink?
}

struct MailIndexDerived {
    let version: Int
    let byRFC: [String: MailIndexRecord]
    let byRFCRealMailbox: [String: MailIndexRecord]
    let byMailboxMessage: [MailIndexMailboxKey: MailIndexRecord]
    let pickerEntries: [MailPickerEntry]
}

struct MailSearchNormalizedEntry {
    let id: String
    let entry: MailIndexEntry
    let subjectLower: String
    let senderLower: String
    let bodyLower: String
}

struct MailSearchNormalized {
    let version: Int
    let entries: [MailSearchNormalizedEntry]
}

public struct MailProjection: Equatable, Sendable {
    public var letters: [AvedoLetter]
    public var threads: [MailThread]
    public var linkedLetterIDs: Set<String>
    public var linkedThreads: Set<String>
}

struct MailProjectionKey: Equatable {
    let mailLinkVersion: Int
    let filter: MailFilter
    let showBlocked: Bool
    let searchAllMailboxes: Bool
    let cardsVersion: Int
    let mailIndexVersion: Int
    let blockedSenders: [String]
    let dayStart: Date
}

struct MailProjectionCacheEntry {
    let key: MailProjectionKey
    let value: MailProjection
}

/// Прогресс фоновой индексации писем. Отдельный ObservableObject, чтобы тики
/// прогресса не перерисовывали окно и не инвалидировали наблюдателей AvedoModel.
@MainActor
public final class MailIndexProgress: ObservableObject {
    @Published public internal(set) var done = 0
    @Published public internal(set) var total = 0
    @Published public internal(set) var running = false

    public init() {}
}

@MainActor
public final class AvedoModel: ObservableObject {
    @Published public var place: Place
    @Published public var query: String {
        didSet {
            queryTextCache = Self.normalizedQuery(query)
            if ready {
                refreshMemory()
                refreshEmbeddingSearch()
            }
        }
    }
    @Published public var showManage: Bool { didSet { persistPlace() } }
    @Published public var showProject: Bool { didSet { persistPlace() } }
    @Published public var showClosed: Bool { didSet { persistPlace() } }
    @Published public var hiddenSections: Set<Section> { didSet { persistPlace() } }
    /// Avedo показывает задачи, заметки и письма в системном Spotlight.
    @Published public var spotlightEnabled: Bool { didSet { persistPlace() } }
    @Published public internal(set) var spotlightIndexStatus: SpotlightIndexStatus = .off
    public func setSpotlightIndexStatus(_ status: SpotlightIndexStatus) { spotlightIndexStatus = status }
    /// Тумблер локального MCP-сервера. Самим сокетом управляет `AvedoMCPController`.
    @Published public var mcpEnabled: Bool { didSet { persistPlace() } }
    /// Отдельный opt-in: разрешить MCP-инструментам создавать и менять задачи.
    @Published public var mcpAllowTaskWrites: Bool { didSet { persistPlace() } }
    @Published public internal(set) var mcpStatus: MCPServerStatus = .off
    public func setMCPStatus(_ status: MCPServerStatus) { mcpStatus = status }
    @Published public var taskFields: [TaskFieldDefinition] {
        didSet {
            analyticsSourceTokens.taskFields &+= 1
            persistPlace()
        }
    }
    @Published public internal(set) var storageNote: String?
    /// Пока идёт восстановление Store, модель не пишет на диск и не запускает
    /// фоновые интеграции: старый снимок не должен затереть новые файлы.
    @Published public internal(set) var storeRestoreInProgress = false
    @Published public var cards: [WorkCard] {
        didSet {
            cardsVersion += 1
            if oldValue != cards, !storeRestoreInProgress, remindersDriver.suppressCount == 0 {
                scheduleRemindersSync(reason: .localChange)
            }
            if !storeRestoreInProgress {
                scheduleEmbeddingIndexRefreshIfNeeded()
            }
        }
    }
    @Published public var decisions: [Decision] { didSet { decisionsVersion += 1 } }
    @Published public var tree: [TreeNode] { didSet { treeVersion += 1 } }
    @Published public var people: [Person] {
        didSet {
            peopleVersion += 1
            if oldValue != people, !storeRestoreInProgress, contactsDriver.suppressCount == 0 {
                scheduleContactsSync(reason: .localChange)
            }
        }
    }
    @Published public var companies: [Company] { didSet { companiesVersion += 1 } }
    @Published public var contracts: [ContractNode] { didSet { contractsVersion += 1 } }
    public internal(set) var cardsVersion = 0
    public internal(set) var decisionsVersion = 0
    public internal(set) var treeVersion = 0
    public internal(set) var peopleVersion = 0
    public internal(set) var companiesVersion = 0
    public internal(set) var contractsVersion = 0
    public internal(set) var answersVersion = 0
    public internal(set) var expandedVersion = 0
    @Published public var expanded: Set<String> { didSet { expandedVersion += 1 } }
    @Published public var answers: [String: String] { didSet { answersVersion += 1 } }
    @Published public var commands: [AgentCommand] { didSet { persistPlace() } }
    @Published public var editingCommandID: String?
    @Published public var agentChoice = false
    @Published public var embeddingProvider: EmbeddingProvider { didSet { persistPlace(); embeddingChoiceChanged() } }
    @Published public var embeddingName: String { didSet { persistPlace(); embeddingChoiceChanged() } }
    @Published public var embeddingBaseURL: String { didSet { persistPlace(); embeddingChoiceChanged() } }
    @Published public var mailAccountOrder: [String] { didSet { persistPlace() } }
    @Published public var mailMailboxOrder: [String] { didSet { persistPlace() } }
    @Published public var mailCollapsedAccounts: [String] { didSet { persistPlace() } }
    @Published public var mailFavoriteMailboxes: [String] { didSet { persistPlace() } }
    @Published public var mailBlockedSenders: [String] { didSet { persistPlace() } }
    @Published public internal(set) var agentRunning = false
    @Published public internal(set) var agentOutput = ""
    @Published public internal(set) var agentSession: PTYAgentSession?
    @Published public internal(set) var agentNote: String?
    @Published public internal(set) var memoryHits: [MemoryHit] = []
    @Published public internal(set) var memoryText: MemoryText?
    @Published public internal(set) var memoryStatus: String?
    @Published public internal(set) var channelHits: [ChannelHit] = []
    @Published public internal(set) var channelText: ChannelText?
    @Published public internal(set) var channelStatus: String?
    @Published public internal(set) var screenSelection = ScreenSelection()
    @Published public internal(set) var bulkNote: String?
    @Published public internal(set) var pendingDeletion: [String] = []
    @Published public internal(set) var morningSources = MorningSources.disconnected
    @Published public internal(set) var taskWindowID: String?
    @Published public internal(set) var taskWindowToken = 0
    /// Карточка проекта/компании/контакта, которую нужно открыть в своём разделе.
    /// Вьюха забирает id и сбрасывает его; хранится только в памяти.
    @Published public internal(set) var openContractID: String?
    @Published public internal(set) var openCompanyID: String?
    @Published public internal(set) var openPersonID: String?
    @Published public internal(set) var calendarDay: Date
    @Published public internal(set) var calendarLink = CalendarLink.notConnected
    /// Причина, по которой события не видны; `nil` — календарь подключён и прочитан.
    @Published public internal(set) var calendarIssue: CalendarIssue?
    /// Время последнего удачного чтения выбранного дня.
    @Published public internal(set) var calendarLastLoaded: Date?
    /// Идёт проверка доступа и чтение: раздел показывает «Проверяю календарь…».
    @Published public internal(set) var calendarChecking = false
    /// Уже прочитанные дни календаря: снимки из раздела «Календарь» и плана дня.
    /// Статистика читает их как есть и ничего не загружает.
    /// Память ограничена: при переполнении вытесняются самые старые дни,
    /// кроме текущего, показанного в разделе «Календарь», и дня плана.
    @Published public internal(set) var calendarDays: [Date: CalendarDay] = [:] {
        didSet {
            analyticsSourceTokens.calendarDays &+= 1
            let pruned = AvedoModel.prunedCalendarDays(
                calendarDays,
                limit: AvedoModel.calendarDayMemoryLimit,
                keeping: calendarDaysToKeep
            )
            if pruned.count != calendarDays.count {
                calendarDays = pruned
            }
        }
    }
    @Published public internal(set) var planEvents: [AvedoEvent] = [] { didSet { planEventsVersion += 1 } }

    public internal(set) var planDay: Date?
    var planEventsVersion = 0
    var dayPlanToken = 0
    var calendarToken = 0
    @Published public internal(set) var mailLink = MailLink.notConnected { didSet { mailLinkVersion += 1 } }
    var mailLinkVersion = 0
    var mailProjectionCache: MailProjectionCacheEntry?
    @Published public internal(set) var mailNote: String?
    /// Причина, по которой письма не показаны; показывается владельцу дословно.
    @Published public internal(set) var mailIssue: MailIssue?
    /// Время последней удачной загрузки писем.
    @Published public internal(set) var mailLastLoaded: Date?
    /// Идёт проверка подключения или чтение почты.
    @Published public internal(set) var mailChecking = false
    /// Автоматически индексировать тела писем после загрузки ящика.
    @Published public var mailAutoIndexEnabled = UserDefaults.standard.bool(forKey: AvedoModel.mailAutoIndexKey) {
        didSet { UserDefaults.standard.set(mailAutoIndexEnabled, forKey: AvedoModel.mailAutoIndexKey) }
    }
    public static let mailAutoIndexKey = "avedo.mail.autoIndex"
    /// Старое `tree.json` уже перенесено в карточки; повторный перенос не нужен.
    public internal(set) var legacyTreeMigrated: Bool
    @Published public var taskLetterNotice: String?
    @Published public var taskNoteNotice: String?
    var notesOpenTask: Task<Void, Never>?
    @Published public internal(set) var mailMailboxID: String?
    @Published public internal(set) var letterBody: AvedoLetterBody?
    @Published public internal(set) var selectedLetterID: String?
    @Published public internal(set) var outgoing: AvedoOutgoing?
    @Published public internal(set) var pendingSend: AvedoOutgoing?
    @Published public internal(set) var mailSignatures: [AvedoSignature] = []
    @Published public internal(set) var mailBodies: [String: String] = [:]
    @Published public internal(set) var mailIndexEntries: [String: MailIndexEntry] = [:] {
        didSet {
            analyticsSourceTokens.mailIndex &+= 1
            scheduleEmbeddingIndexRefreshIfNeeded()
        }
    }
    public let mailIndexProgress = MailIndexProgress()
    public var mailIndexDone: Int { mailIndexProgress.done }
    public var mailIndexTotal: Int { mailIndexProgress.total }
    public var mailIndexRunning: Bool { mailIndexProgress.running }
    @Published public internal(set) var mailArrived: [AvedoLetter] = []
    @Published public internal(set) var mailArrivalToken = 0
    @Published public internal(set) var notesLink = NotesLink.notConnected {
        didSet { notesLinkVersion += 1 }
    }
    var notesLinkVersion = 0
    var notesIndexVersion = 0
    @Published public internal(set) var notesNote: AvedoNoteBody?
    @Published public internal(set) var notesNoteLoading = false
    @Published public internal(set) var notesNoteNotice: String?
    @Published public internal(set) var notesIndexEntries: [String: NotesIndexEntry] = [:] {
        didSet {
            notesIndexVersion += 1
            analyticsSourceTokens.notesIndex &+= 1
            scheduleEmbeddingIndexRefreshIfNeeded()
        }
    }
    @Published public internal(set) var notesSelectedID: String?
    @Published public internal(set) var notesLoading = false
    @Published public internal(set) var notesLoadedAt: Date?
    @Published public internal(set) var notesFolderMap = NotesFolderMap()
    @Published public internal(set) var artifactsMap = ArtifactsMap() {
        didSet { analyticsSourceTokens.artifacts &+= 1 }
    }
    @Published public internal(set) var artifactsSearchHits: [ArtifactSearchHit] = []
    @Published public internal(set) var artifactsSearching = false
    @Published public var artifactsNotice: String?
    @Published public var artifactsSearchNotice: String?
    @Published public internal(set) var notesIndexDone = 0
    @Published public internal(set) var notesIndexTotal = 0
    @Published public internal(set) var notesIndexRunning = false
    @Published public internal(set) var notesIndexNotice: String?
    @Published public internal(set) var notesOpenReaderToken = 0
    @Published public internal(set) var embeddingIndexReady = false
    @Published public internal(set) var embeddingIndexCount = 0
    @Published public internal(set) var embeddingIndexBuiltAt: Date?
    @Published public internal(set) var embeddingIndexRunning = false
    @Published public internal(set) var embeddingIndexDone = 0
    @Published public internal(set) var embeddingIndexTotal = 0
    @Published public internal(set) var embeddingIndexNotice: String?
    @Published public internal(set) var semanticHits: [SemanticHit] = []
    @Published public internal(set) var semanticNotice: String?
    @Published public internal(set) var semanticMailIDs: Set<String> = []
    @Published public internal(set) var remindersStatus = RemindersStatus.idle
    /// Последний прочитанный список «Avedo» из «Напоминаний»; `nil` — ещё не читался.
    /// Статистика читает его как есть и не запрашивает доступ.
    @Published public internal(set) var remindersSnapshot: RemindersListSnapshot? {
        didSet { analyticsSourceTokens.reminders &+= 1 }
    }
    @Published public internal(set) var remindersNotice: String?
    @Published public internal(set) var remindersSyncing = false
    @Published public internal(set) var remindersOutcome: RemindersSyncOutcome?
    /// Список «Avedo» лежит в локальном хранилище и не попадёт на телефон.
    /// Известно из последнего снимка или из `reminders-map.json`; до первого чтения — `false`.
    @Published public internal(set) var remindersListIsLocal = false
    var remindersListInfoLoaded = false
    @Published public internal(set) var contactsStatus = ContactsStatus.idle
    @Published public internal(set) var contactsNotice: String?
    @Published public internal(set) var contactsSyncing = false
    @Published public internal(set) var contactsOutcome: ContactsSyncOutcome?
    var knownMailIDs: Set<String>?
    var knownMailboxID: String?
    public var mailSendDelay: TimeInterval = 3
    public var mailIndexFileURL: URL?
    public var mailCacheFileURL: URL?
    var mailHydratedFromCache = false
    var sendTask: Task<Void, Never>?
    var mailIndexTask: Task<Void, Never>?
    var mailIndexPauses = 0
    var mailIndexLoadTask: Task<Void, Never>?
    var mailIndexLoading = false
    var mailIndexReader: (@Sendable (URL) -> [String: MailIndexEntry]?)?
    var mailIndexDirty = false
    var mailIndexWriteInFlight = 0
    var mailIndexVersion = 0
    var mailSearchCache: [MailSearchKey: [AvedoLetter]] = [:]
    var mailSearchCacheOrder: [MailSearchKey] = []
    var mailSearchNormalized: MailSearchNormalized?
    var mailIndexDerivedCache: MailIndexDerived?
    var mailPickerCache: [MailPickerQueryKey: [TaskLetterLink]] = [:]
    var mailPickerCacheOrder: [MailPickerQueryKey] = []
    var mailSnippetCache: [String: String] = [:]
    var mailLinkedKeysCache: Set<String>?
    var mailLinkedKeysVersion = -1
    var mailCardsByLinkKeyCache: [String: [Int]]?
    var mailCardsByLinkKeyVersion = -1
    var mailPictureCache: [MailPictureCacheKey: MailPictureCacheEntry] = [:]
    var mailPictureCacheOrder: [MailPictureCacheKey] = []
    var mailCacheTTL: TimeInterval = 180
    var mailCacheNow: () -> Date = { Date() }
    var mailIndexSaveTask: Task<Void, Never>?
    var mailIndexWriteTask: Task<Void, Never>?
    var mailIndexDebounce: TimeInterval = 0.3
    var letterCache: [String: AvedoLetterBody] = [:]
    var letterCacheOrder: [String] = []

    public internal(set) var morningExternalReads = 0

    var morningSourceReader: (() -> MorningSources)?
    var morningDay: String?
    var store: AvedoStoring?
    var memory: (any MemoryStoring)?
    var channel: (any ChannelStoring)?
    var embeddingCalculator: (any EmbeddingCalculating)?
    var embeddingIndex: EmbeddingIndex? {
        didSet { clearSemanticSearchCache() }
    }
    var embeddingIndexLoaded = false
    var embeddingIndexFileURL: URL?
    var embeddingIndexTask: Task<Void, Never>?
    var embeddingBackgroundTask: Task<Void, Never>?
    var embeddingBackgroundDebounce: TimeInterval = 2.0
    var embeddingBackgroundUpdatesEnabled = false
    var embeddingIndexRefreshPending = false
    var lastEmbeddingBackgroundActivation = Date.distantPast
    var semanticSearchTask: Task<Void, Never>?
    var semanticGeneration = 0
    var semanticTaskIDs: Set<String> = []
    var semanticMailTask: Task<Void, Never>?
    var semanticMailGeneration = 0
    var semanticMailQueryKey = ""
    var semanticQueryCache: [String: [SemanticHit]] = [:]
    var semanticQueryCacheOrder: [String] = []
    let semanticQueryCacheLimit = 8
    let globalSearchPreparedCache = GlobalSearchPreparedCache()
    var globalSearchCacheToken = 0
    var cardsDerivedCache: CardsDerived?
    var decisionsDerivedCache: DecisionsDerived?
    var cardIndexCache: CardIndex?
    var decisionIndexCache: DecisionIndex?
    var treeRowsCache: TreeRowsCacheEntry?
    var waitingCache: WaitingCacheEntry?
    var cardsLookupCache: CardsLookup?
    var personCountsCache: PersonCountsCacheEntry?
    var companyNamesCache: CompanyNamesCacheEntry?
    var companyCountsCache: CompanyCountsCacheEntry?
    var peopleByCompanyCache: PeopleByCompanyCacheEntry?
    var contractsByCompanyCache: ContractsByCompanyCacheEntry?
    var contractIndexCache: ContractIndex?
    var branchOptionsCache: BranchOptionsCacheEntry?
    var customerOptionsCache: CustomerOptionsCacheEntry?
    var customerPeopleCache: PeopleSliceCacheEntry?
    var responsiblePeopleCache: PeopleSliceCacheEntry?
    var responsibleNamesCache: NamesCacheEntry?
    var dayPlanCache: DayPlanCacheEntry?
    var cardsDerivedBuilds = 0
    var decisionsDerivedBuilds = 0
    var cardIndexBuilds = 0
    var decisionIndexBuilds = 0
    var treeRowsBuilds = 0
    var waitingBuilds = 0
    var cardsLookupBuilds = 0
    var personCountsBuilds = 0
    var companyNamesBuilds = 0
    var companyCountsBuilds = 0
    var contractIndexBuilds = 0
    var branchOptionsBuilds = 0
    var customerOptionsBuilds = 0
    var dayPlanBuilds = 0
    var calendarStore: (any CalendarStoring)? = nil
    var mailStore: (any MailStoring)? = nil
    var notesStore: (any NotesStoring)? = nil
    var notesTextCopyPendingID: String? = nil
    var remindersStore: (any RemindersStoring)? = nil
    var contactsStore: (any ContactsStoring)? = nil
    public var remindersMapFileURL: URL?
    public var contactsMapFileURL: URL?
    public var artifactsMapFileURL: URL?
    var artifactsSearch: (any ArtifactSearching)?
    var artifactsMapLoaded = false
    var artifactsSearchGeneration = 0
    var artifactSpaceCache: ArtifactSpaceCache?
    /// Версии источников для кэша фактов: меняются при присвоении свойств.
    var analyticsSourceTokens = AnalyticsSourceTokens()
    /// Версия всех данных, из которых собираются факты.
    var analyticsFactsVersion: AnalyticsFactsVersion {
        AnalyticsFactsVersion(
            cards: cardsVersion,
            people: peopleVersion,
            companies: companiesVersion,
            contracts: contractsVersion,
            sources: analyticsSourceTokens
        )
    }
    var analyticsFactsCache: AnalyticsFactsCache?
    /// Сколько раз строились факты аналитики; нужен тестам кэша.
    var analyticsFactsBuilds = 0
    /// Число строк отчётов для списка: один расчёт на версию данных и отчёт.
    var analyticsRowCountCache: [String: AnalyticsRowCountCacheEntry] = [:]
    /// Сколько раз считалось число строк для списка; нужен тестам кэша.
    var analyticsRowCountBuilds = 0
    /// Сохранённые отчёты из `analytics.json`. В undo-историю задач не попадают.
    @Published public internal(set) var analyticsReports: [AnalyticsReport] = []
    /// Сохранённые диаграммы: представления над отчётами, без своих данных.
    @Published public internal(set) var analyticsCharts: [AnalyticsChart] = []
    /// Сохранённые дашборды: раскладка виджетов над отчётами и диаграммами.
    @Published public internal(set) var analyticsDashboards: [AnalyticsDashboard] = []
    /// Активный отчёт раздела «Статистика»; `nil` — показан список.
    @Published public internal(set) var analyticsSelectedReportID: String?
    /// Активный дашборд раздела «Статистика»; `nil` — показан список.
    @Published public internal(set) var analyticsSelectedDashboardID: String?
    /// Ключи `analytics.json`, которых текущая модель не знает.
    var analyticsExtras: [String: AnalyticsJSON] = [:]
    /// Планировщик автосинхронизации задач с «Напоминаниями».
    lazy var remindersDriver = makeRemindersSyncDriver()
    /// Планировщик автосинхронизации людей с «Контактами».
    lazy var contactsDriver = makeContactsSyncDriver()
    /// Автосинхронизация по триггерам; ручной `syncReminders()` работает всегда.
    public var remindersAutoSyncEnabled: Bool {
        get { remindersDriver.enabled }
        set { remindersDriver.enabled = newValue }
    }
    /// Автосинхронизация людей с «Контактами»; ручной `syncContacts()` работает всегда.
    public var contactsAutoSyncEnabled: Bool {
        get { contactsDriver.enabled }
        set { contactsDriver.enabled = newValue }
    }
    var remindersDebounceTask: Task<Void, Never>? { remindersDriver.debounceTask }
    var contactsDebounceTask: Task<Void, Never>? { contactsDriver.debounceTask }
    var remindersNow: () -> Date {
        get { remindersDriver.now }
        set { remindersDriver.now = newValue }
    }
    var remindersSleep: (TimeInterval) async -> Void {
        get { remindersDriver.sleep }
        set { remindersDriver.sleep = newValue }
    }
    var remindersLocalDebounce: TimeInterval {
        get { remindersDriver.localDebounce }
        set { remindersDriver.localDebounce = newValue }
    }
    var remindersStoreChangeDebounce: TimeInterval {
        get { remindersDriver.storeChangeDebounce }
        set { remindersDriver.storeChangeDebounce = newValue }
    }
    var remindersMinAutoInterval: TimeInterval {
        get { remindersDriver.minAutoInterval }
        set { remindersDriver.minAutoInterval = newValue }
    }
    var remindersFailureThrottle: TimeInterval {
        get { remindersDriver.failureThrottle }
        set { remindersDriver.failureThrottle = newValue }
    }
    var remindersFallbackInterval: TimeInterval {
        get { remindersDriver.fallbackInterval }
        set { remindersDriver.fallbackInterval = newValue }
    }
    var contactsNow: () -> Date {
        get { contactsDriver.now }
        set { contactsDriver.now = newValue }
    }
    var contactsSleep: (TimeInterval) async -> Void {
        get { contactsDriver.sleep }
        set { contactsDriver.sleep = newValue }
    }
    var contactsLocalDebounce: TimeInterval {
        get { contactsDriver.localDebounce }
        set { contactsDriver.localDebounce = newValue }
    }
    var contactsStoreChangeDebounce: TimeInterval {
        get { contactsDriver.storeChangeDebounce }
        set { contactsDriver.storeChangeDebounce = newValue }
    }
    var contactsMinAutoInterval: TimeInterval {
        get { contactsDriver.minAutoInterval }
        set { contactsDriver.minAutoInterval = newValue }
    }
    var contactsFailureThrottle: TimeInterval {
        get { contactsDriver.failureThrottle }
        set { contactsDriver.failureThrottle = newValue }
    }
    var contactsFallbackInterval: TimeInterval {
        get { contactsDriver.fallbackInterval }
        set { contactsDriver.fallbackInterval = newValue }
    }
    public var notesIndexFileURL: URL?
    public var notesFoldersFileURL: URL?
    public var notesCacheFileURL: URL?
    var notesLoadToken = 0
    var notesReadToken = 0
    var notesIndexLoaded = false
    var notesFoldersLoaded = false
    var notesIndexTask: Task<Void, Never>?
    var notesIndexGeneration = 0
    var notesIndexBatchLimit = 150
    var notesWikiCache: NotesWikiCacheEntry?
    var notesWikiBuilds = 0
    var channelGeneration = 0
    var channelTask: Task<Void, Never>?
    var memoryGeneration = 0
    var memoryTask: Task<Void, Never>?
    var lastSearchQuery: String?
    var lastSearchEmbedding: EmbeddingChoice?
    var mailLoadToken = 0
    var mailLetterToken = 0
    var outgoingToken = 0

    let runner: any AgentRunning
    var ready = false
    var lastSaved: AvedoSnapshot?
    var persistSuppressed = 0
    var undoStack: [AvedoSnapshot] = []
    var isUndoing = false
    var undoGroupDepth = 0
    var undoGroupRecorded = false
    /// Ключ и время последней серии автосохранения: повторная запись той же
    /// формы в окне `undoCoalesceWindow` не добавляет новый шаг отмены.
    var undoSeriesKey: String?
    var undoSeriesTime: Date?
    var undoCoalesceWindow: TimeInterval = 1.75
    var undoNow: () -> Date = { Date() }
    @Published public internal(set) var canUndo = false
    var choiceTaken = false
    public var taskSearchEmbedding: EmbeddingChoice { embeddingChoice }
    public let quadrants: [Quadrant] = [
        Quadrant(id: 1, title: "Важно и срочно"),
        Quadrant(id: 2, title: "Важно, не срочно"),
        Quadrant(id: 3, title: "Срочно, не важно"),
        Quadrant(id: 4, title: "Не срочно и не важно"),
    ]

    public init(
        snapshot: AvedoSnapshot,
        store: AvedoStoring?,
        memory: (any MemoryStoring)? = nil,
        channel: (any ChannelStoring)? = nil,
        runner: any AgentRunning = ProcessAgentRunner()
    ) {
        self.place = snapshot.settings.place
        self.query = ""
        self.queryTextCache = ""
        self.showManage = snapshot.settings.showManage
        self.showProject = snapshot.settings.showProject
        self.showClosed = snapshot.settings.showClosed
        self.hiddenSections = snapshot.settings.hiddenSections
        self.spotlightEnabled = snapshot.settings.spotlightEnabled
        self.mcpEnabled = snapshot.settings.mcpEnabled
        self.mcpAllowTaskWrites = snapshot.settings.mcpAllowTaskWrites
        self.taskFields = snapshot.settings.taskFields
        self.legacyTreeMigrated = snapshot.settings.legacyTreeMigrated
        self.cards = snapshot.cards
        self.decisions = snapshot.decisions
        self.tree = snapshot.tree
        self.people = snapshot.people
        self.companies = snapshot.companies
        self.contracts = snapshot.contracts
        self.expanded = snapshot.settings.expanded
        self.answers = snapshot.answers
        self.commands = snapshot.settings.commands
        self.embeddingProvider = snapshot.settings.embedding.provider
        self.embeddingName = snapshot.settings.embedding.name
        self.embeddingBaseURL = snapshot.settings.embedding.baseURL
        self.mailAccountOrder = snapshot.settings.mailAccountOrder
        self.mailMailboxOrder = snapshot.settings.mailMailboxOrder
        self.mailCollapsedAccounts = snapshot.settings.mailCollapsedAccounts
        self.mailFavoriteMailboxes = snapshot.settings.mailFavoriteMailboxes
        self.mailBlockedSenders = snapshot.settings.mailBlockedSenders
        self.runner = runner
        self.memory = memory
        self.channel = channel
        self.storageNote = nil
        self.store = store
        self.calendarDay = Calendar.current.startOfDay(for: Date())
        let analytics = store?.loadAnalytics() ?? .empty
        self.analyticsReports = analytics.reports
        self.analyticsCharts = analytics.charts
        self.analyticsDashboards = analytics.dashboards
        self.analyticsSelectedReportID = analytics.selectedReport
        self.analyticsSelectedDashboardID = analytics.selectedDashboard
        self.analyticsExtras = analytics.extras
        self.lastSaved = snapshot
        self.ready = true
        migrateLegacyTreeIfNeeded()
    }

    @discardableResult
    func updateCard(_ id: String, _ change: (inout WorkCard) -> Void) -> Bool {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return false }
        var next = cards
        change(&next[index])
        guard next[index] != cards[index] else { return false }
        cards = next
        persist()
        return true
    }

    func nextID(prefix: String, taken: Set<String>) -> String {
        var id = ""
        repeat {
            id = "\(prefix)-\(UUID().uuidString.lowercased())"
        } while taken.contains(id)
        return id
    }

    func trimmedNonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func trimmedOrNil(_ value: String?) -> String? {
        guard let value else { return nil }
        return trimmedNonEmpty(value)
    }

    func openCreatedTask(_ id: String, layout: TaskLayout) {
        place.section = .tasks
        place.taskLayout = layout
        place.cardID = id
        persistPlace()
        requestRemindersAccessIfNeeded()
    }

    public func use(_ memory: any MemoryStoring) {
        memoryTask?.cancel()
        memoryTask = nil
        memoryGeneration += 1
        self.memory = memory
        lastSearchQuery = nil
    }

    public func use(_ channel: any ChannelStoring) {
        self.channel = channel
        lastSearchQuery = nil
    }

    public func use(_ calculator: any EmbeddingCalculating) {
        embeddingCalculator = calculator
        refreshEmbeddingSearch()
    }

    func embeddingChoiceChanged() {
        embeddingIndexReady = embeddingIndex?.isCurrent(for: embeddingChoice) ?? false
        clearSemanticSearchCache()
        semanticHits = []
        semanticNotice = nil
        if !semanticTaskIDs.isEmpty {
            semanticTaskIDs = []
            cardsDerivedCache = nil
        }
        refreshEmbeddingSearch()
        if embeddingIndexReady {
            scheduleEmbeddingIndexRefreshIfNeeded()
        }
    }

    public func use(_ calendar: any CalendarStoring) {
        calendarStore = calendar
        if place.section == .calendar {
            loadCalendar(force: false)
        }
    }

    public func use(_ mail: any MailStoring) {
        mailStore = mail
    }

    public func use(_ notes: any NotesStoring) {
        stopNotesIndexing()
        notesStore = notes
    }

    public var selection: Selection {
        guard let id = place.cardID else { return .none }
        if decision(id) != nil { return .decision(id) }
        if card(id) != nil { return .card(id) }
        if node(id) != nil { return .node(id) }
        return .none
    }

    public var waiting: [WaitingItem] {
        waitingItems()
    }

    public func isSectionVisible(_ section: Section) -> Bool {
        !hiddenSections.contains(section) || !section.canHide
    }

    public func setSectionVisible(_ section: Section, _ visible: Bool) {
        guard section.canHide else { return }
        if visible {
            hiddenSections.remove(section)
        } else {
            hiddenSections.insert(section)
            if place.section == section {
                place.section = .today
                resetScreenSelection()
            }
        }
        persistPlace()
    }

    /// При запуске показываем «Сегодня», не дожидаясь почты, календаря и заметок.
    public func startOnToday() {
        place.section = .today
        resetScreenSelection()
        persistPlace()
    }

    public func show(section: Section) {
        guard isSectionVisible(section) else { return }
        AvedoPerf.mark("section.begin \(section.rawValue)")
        place.section = section
        resetScreenSelection()
        persistPlace()
        if section == .calendar {
            loadCalendar(force: false)
        }
        if section == .mail {
            loadMail()
        } else {
            stopMailIndexing()
        }
        if section == .notes {
            loadNotes()
        } else {
            stopNotesIndexing()
        }
        if section == .tasks {
            requestRemindersAccessIfNeeded()
        }
        if section == .people {
            requestContactsAccessIfNeeded()
        }
        if section == .artifacts {
            loadArtifactsMapIfNeeded()
        }
    }

    public func show(layout: TaskLayout) {
        place.section = .tasks
        place.taskLayout = layout
        resetScreenSelection()
        persistPlace()
        requestRemindersAccessIfNeeded()
    }

    func localDay(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        LocalDay.key(date, calendar: calendar)
    }

    private var queryTextCache = ""

    static func normalizedQuery(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var queryText: String {
        queryTextCache
    }

    public var hasQuery: Bool {
        !queryText.isEmpty
    }

    func matches(_ card: WorkCard) -> Bool {
        contains(card.id + " " + card.title)
    }

    func matches(_ decision: Decision) -> Bool {
        contains(decision.id + " " + decision.title)
    }

    func contains(_ text: String) -> Bool {
        queryText.isEmpty || text.lowercased().contains(queryText)
    }
}
