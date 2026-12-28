/// One place `UsageHistory` keeps timestamps: a `UserDefaults` suite in the app, a dictionary in the tests.
protocol UsageHistoryStore {
    func value(_ key: String) -> Any?
    /// Must store all of `values` or none, whenever the app is killed: a fold is only safe to interrupt
    /// because its timestamps and its batch number arrive together.
    func write(_ values: [String: Any])
}

/// The timestamps behind the usage counters, split so that a save costs the same however long the history is.
/// `UsageHistorySpecs.md` has the layout and why an interrupted fold neither loses nor repeats an entry.
struct UsageHistory {
    static let keys = ["triggers", "searches", "triggersExtraShortcuts"]
    static let batchKey = "batch"
    static let foldedBatchKey = "foldedBatch"
    static let foldedCountsKey = "foldedCounts"
    private static let noEntries = Dictionary(uniqueKeysWithValues: keys.map { ($0, [Int]()) })
    private let archive: UsageHistoryStore
    private let recent: UsageHistoryStore
    private let foldSize: Int
    private var archived = noEntries
    /// Not in the archive yet. Everything here belongs to `batch`.
    private var pending = noEntries
    /// The batch before `batch`. The recent store keeps it until the next fold, in case the Mac stops before the
    /// archive that took it in is on disk.
    private var lastFolded = noEntries
    private var batch: Int
    private var unsaved = false
    private var unreadable = Set<String>()

    /// A larger `foldSize` makes each save bigger, a smaller one rewrites the whole archive more often. 500 is
    /// near the cheapest total for a year of heavy use.
    init(archive: UsageHistoryStore, recent: UsageHistoryStore, foldSize: Int = 500) {
        self.archive = archive
        self.recent = recent
        self.foldSize = foldSize
        let folded = archive.value(Self.foldedBatchKey) as? Int ?? 0
        let stored = recent.value(Self.batchKey) as? Int ?? 0
        batch = max(folded + 1, stored)
        archived = load(archive)
        guard stored >= folded else { return }
        let entries = load(recent)
        let counts = recent.value(Self.foldedCountsKey) as? [String: Int] ?? [:]
        for key in Self.keys {
            let previous = max(0, counts[key] ?? 0)
            switch stored - folded {
            case 0: lastFolded[key] = Array(entries[key]!.dropFirst(previous))
            case 1:
                lastFolded[key] = Array(entries[key]!.prefix(previous))
                pending[key] = Array(entries[key]!.dropFirst(previous))
            default: pending[key] = entries[key]!
            }
        }
    }

    /// Whether anything was recorded; nil when what is stored can't be read.
    func hasEntries(_ key: String) -> Bool? {
        if !archived[key]!.isEmpty || !pending[key]!.isEmpty { return true }
        return unreadable.contains(key) ? nil : false
    }

    func count(_ key: String, since threshold: Int) -> Int {
        [archived, pending].reduce(0) { $0 + $1[key]!.reduce(0) { $1 >= threshold ? $0 + 1 : $0 } }
    }

    mutating func record(_ key: String, at timestamp: Int) {
        pending[key]!.append(timestamp)
        unsaved = true
    }

    mutating func save() {
        guard unsaved else { return }
        guard pending.values.reduce(0, { $0 + $1.count }) < foldSize else { return fold() }
        let entries = lastFolded.merging(pending) { $0 + $1 }
        recent.write((entries as [String: Any]).merging([Self.batchKey: batch, Self.foldedCountsKey: lastFolded.mapValues { $0.count }]) { $1 })
        unsaved = false
    }

    /// Moves the pending entries into the archive. The recent store is left as it is: its batch now counts as
    /// folded.
    mutating func fold(droppingBefore cutoff: Int = .min) {
        var changed = [String: [Int]]()
        for key in Self.keys {
            let kept = (archived[key]! + pending[key]!).filter { $0 >= cutoff }
            guard !pending[key]!.isEmpty || kept.count != archived[key]!.count else { continue }
            changed[key] = kept
        }
        guard !changed.isEmpty else { return }
        let folds = pending.values.contains { !$0.isEmpty }
        archive.write((changed as [String: Any]).merging(folds ? [Self.foldedBatchKey: batch] : [:]) { $1 })
        archived.merge(changed) { $1 }
        unreadable.subtract(changed.keys)
        guard folds else { return }
        lastFolded = pending
        pending = Self.noEntries
        batch += 1
        unsaved = false
    }

    private mutating func load(_ store: UsageHistoryStore) -> [String: [Int]] {
        var entries = Self.noEntries
        for key in Self.keys {
            guard let raw = store.value(key) else { continue }
            if let timestamps = raw as? [Int] { entries[key] = timestamps } else { unreadable.insert(key) }
        }
        return entries
    }
}
