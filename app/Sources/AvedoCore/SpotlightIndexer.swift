import Combine
import Foundation

/// Держит системный индекс Spotlight в соответствии с данными стола.
/// План собирается из задач, заметок и писем; при выключенном тумблере
/// системный индекс не трогается, при выключении домен удаляется.
@MainActor
public final class SpotlightIndexer {
    private let index: any SpotlightIndexing
    private let debounce: Duration
    private weak var model: AvedoModel?
    private var lastItems: [String: SpotlightItem] = [:]
    private var appliedEnabled = false
    private var hasIndexed = false
    private var pending: Task<Void, Never>?
    private var subscription: AnyCancellable?
    private var applying = false
    private var needsAnotherPass = false

    public init(index: any SpotlightIndexing, debounce: Duration = .milliseconds(1500)) {
        self.index = index
        self.debounce = debounce
    }

    public func attach(model: AvedoModel, autoSync: Bool = true, observe: Bool = true) {
        if self.model === model, subscription != nil { return }
        self.model = model
        if observe {
            subscription = Publishers.CombineLatest4(
                model.$cards,
                model.$notesIndexEntries,
                model.$mailIndexEntries,
                model.$spotlightEnabled
            )
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.schedule() }
            }
        }
        if autoSync {
            schedule(full: true)
        }
    }

    public func detach() {
        pending?.cancel()
        pending = nil
        subscription = nil
        model = nil
        lastItems = [:]
        appliedEnabled = false
        hasIndexed = false
    }

    /// Взводит пересборку с задержкой; частые правки не дёргают Spotlight.
    public func schedule(full: Bool = false) {
        pending?.cancel()
        let delay = debounce
        pending = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.apply(full: full)
        }
    }

    public func waitForPending() async {
        await pending?.value
    }

    /// Немедленная синхронизация: для смены тумблера и тестов.
    public func apply(full: Bool = false) async {
        if applying {
            needsAnotherPass = true
            return
        }
        applying = true
        defer {
            applying = false
            if needsAnotherPass {
                needsAnotherPass = false
                schedule()
            }
        }
        await perform(full: full)
    }

    private func perform(full: Bool) async {
        guard let model else { return }

        guard model.spotlightEnabled else {
            let shouldClear = appliedEnabled || hasIndexed
            appliedEnabled = false
            hasIndexed = false
            lastItems = [:]
            guard shouldClear else {
                model.setSpotlightIndexStatus(.off)
                return
            }
            model.setSpotlightIndexStatus(.indexing)
            let error = await index.deleteDomain()
            model.setSpotlightIndexStatus(error == nil ? .off : .failed)
            log(error)
            return
        }

        guard index.isAvailable else {
            model.setSpotlightIndexStatus(.unavailable)
            return
        }

        model.loadNotesIndexIfNeeded()
        model.loadMailIndexIfNeeded()
        let cards = model.cards
        let notes = Array(model.notesIndexEntries.values)
        let mail = model.mailIndexEntries
        model.setSpotlightIndexStatus(.indexing)
        let plan = await Task.detached(priority: .utility) {
            SpotlightIndexPlan.build(cards: cards, notes: notes, mail: mail)
        }.value
        guard model.spotlightEnabled else { return }

        let rebuild = full || !appliedEnabled || !hasIndexed
        if rebuild {
            if let error = await index.deleteDomain() {
                model.setSpotlightIndexStatus(.failed)
                log(error)
                return
            }
            lastItems = [:]
        }

        var current: [String: SpotlightItem] = [:]
        current.reserveCapacity(plan.items.count)
        for item in plan.items {
            current[item.id] = item
        }
        let changed = plan.items.filter { lastItems[$0.id] != $0 }
        let removed = lastItems.keys.filter { current[$0] == nil }

        if !changed.isEmpty, let error = await index.index(changed) {
            model.setSpotlightIndexStatus(.failed)
            log(error)
            return
        }
        if !removed.isEmpty, let error = await index.delete(identifiers: Array(removed)) {
            model.setSpotlightIndexStatus(.failed)
            log(error)
            return
        }

        lastItems = current
        appliedEnabled = true
        hasIndexed = true
        model.setSpotlightIndexStatus(.ready)
    }

    private func log(_ error: Error?) {
        guard let error else { return }
        NSLog("Avedo Spotlight: %@", error.localizedDescription)
    }
}

/// Ссылка из Spotlight может прийти до готовности модели при запуске из
/// системного поиска. Очередь хранит её до `attach`.
@MainActor
public final class SpotlightDeepLinkQueue {
    private var pending: [SpotlightDeepLinkTarget] = []

    public init() {}

    public var isEmpty: Bool { pending.isEmpty }

    public func enqueue(_ target: SpotlightDeepLinkTarget) {
        pending.append(target)
    }

    public func takeAll() -> [SpotlightDeepLinkTarget] {
        let targets = pending
        pending = []
        return targets
    }
}
