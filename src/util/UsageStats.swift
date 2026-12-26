/// Usage counters, stored as a list of unix-second timestamps per key.
///
/// The timestamps are the storage format, not an implementation detail: `count(_:since:)` slices them by a
/// date window, so nothing here may round, bucket or de-duplicate them.
///
/// `UsageHistory` decides what is written where. This keeps it on `writeQueue`, which also reads it, and
/// debounces its saves.
struct UsageStats {
    /// The archive, then the entries not yet folded into it. Two suites because macOS rewrites a suite's whole
    /// file when any of its keys changes.
    static let suiteNames = ["\(App.bundleIdentifier).usage", "\(App.bundleIdentifier).usage.recent"]
    private static let writeQueue = DispatchQueue(label: "UsageStats.writeQueue", qos: .utility)
    private static let maxAge: TimeInterval = 365 * 24 * 3600
    /// A summon burst (hold-to-cycle) records repeatedly; coalescing costs at most this much unsaved data
    /// if the app is killed rather than quit, which for usage counters is a better trade than one write per
    /// summon. `flushNow` covers the normal quit.
    private static let flushDelay: TimeInterval = 2
    private(set) static var searchRecordedThisSession = false

    /// `writeQueue`-owned, and loaded there on first use.
    private static var history = load()
    private static var flushScheduled = false
    #if DEBUG
    /// Set by `QaSurfaces`, so the counts the About window quotes are the same on every run.
    /// Read in place of what is stored; recording still goes to the real history.
    static var qaPinned: [String: [Int]]?

    /// Forgets what is in memory too: the fold on quit would store it all again.
    static func wipeForQa() {
        writeQueue.sync {
            suiteNames.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
            history = load()
        }
    }
    #endif

    static func recordTrigger(_ shortcutIndex: Int) {
        let timestamp = Int(Date().timeIntervalSince1970)
        record("triggers", at: timestamp)
        if shortcutIndex > 0 && shortcutIndex < Preferences.maxShortcutCount {
            record("triggersExtraShortcuts", at: timestamp)
            SearchDiscoveryHint.shared.extraShortcutWasUsed()
        }
    }

    static func recordSearchIfFirst() {
        guard !searchRecordedThisSession else { return }
        searchRecordedThisSession = true
        SearchDiscoveryHint.shared.searchWasUsed()
        record("searches")
    }

    /// Read once off-main; malformed stored data remains unknown instead of advertising unused Search.
    static func loadPreviousSearch(_ completion: @escaping (Bool?) -> Void) {
        loadHasEntries("searches", completion)
    }

    static func loadPreviousExtraShortcut(_ completion: @escaping (Bool?) -> Void) {
        loadHasEntries("triggersExtraShortcuts", completion)
    }

    static func resetSession() {
        searchRecordedThisSession = false
    }

    static func count(_ key: String, since date: Date) -> Int {
        let threshold = Int(date.timeIntervalSince1970)
        return writeQueue.sync {
            #if DEBUG
            if let qaPinned { return (qaPinned[key] ?? []).filter { $0 >= threshold }.count }
            #endif
            return history.count(key, since: threshold)
        }
    }

    static func formatCount(_ n: Int) -> String { UsageStatsTestable.formatCount(n) }

    static func prune() {
        let cutoff = Int(Date().timeIntervalSince1970 - maxAge)
        writeQueue.async { history.fold(droppingBefore: cutoff) }
    }

    /// Write any pending entries synchronously, into the archive, where an older Kycle finds them too. Called
    /// from `applicationWillTerminate`; a SIGTERM/crash skips it and loses at most `flushDelay` worth of counters.
    static func flushNow() {
        writeQueue.sync { history.fold() }
    }

    private static func record(_ key: String, at timestamp: Int = Int(Date().timeIntervalSince1970)) {
        writeQueue.async {
            history.record(key, at: timestamp)
            scheduleFlushOnQueue()
        }
    }

    private static func loadHasEntries(_ key: String, _ completion: @escaping (Bool?) -> Void) {
        writeQueue.async {
            let used = history.hasEntries(key)
            DispatchQueue.main.async { completion(used) }
        }
    }

    // MARK: - writeQueue-only

    private static func load() -> UsageHistory {
        UsageHistory(archive: UsageSuite(name: suiteNames[0]), recent: UsageSuite(name: suiteNames[1]))
    }

    private static func scheduleFlushOnQueue() {
        guard !flushScheduled else { return }
        flushScheduled = true
        writeQueue.asyncAfter(deadline: .now() + flushDelay) {
            flushScheduled = false
            history.save()
        }
    }
}

private struct UsageSuite: UsageHistoryStore {
    let name: String

    func value(_ key: String) -> Any? {
        CFPreferencesCopyValue(key as CFString, name as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// `CFPreferencesSetMultiple` sends every key in one message; `UserDefaults` only has one message per key,
    /// and a kill between two of them would store a fold without its batch number.
    func write(_ values: [String: Any]) {
        CFPreferencesSetMultiple(values as CFDictionary, nil, name as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}
