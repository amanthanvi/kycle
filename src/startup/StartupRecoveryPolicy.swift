import Foundation
import Darwin

struct StartupRecoveryRecord: Codable, Equatable {
    /// One delay per timed restart; the failure after the last one shows the window.
    static let restartDelays: [TimeInterval] = [1, 3, 5, 10, 20, 30]
    /// An episode the user started with Try again answers as quickly as 1.0.0 did.
    static let restartDelaysAfterTryAgain: [TimeInterval] = [1, 3]
    static let maxResumes = 3
    var failures: Int
    var resumes = 0
    var generation: UUID
    var boot: String
    /// Written by Try again with no failure yet; the episode's later failures keep it.
    var afterTryAgain = false

    var delays: [TimeInterval] { afterTryAgain ? Self.restartDelaysAfterTryAgain : Self.restartDelays }
    var maxFailures: Int { delays.count + 1 }
    var isAtWindow: Bool { failures == maxFailures }
    var canResume: Bool { resumes < Self.maxResumes }
    var isValid: Bool { ((afterTryAgain ? 0 : 1)...maxFailures).contains(failures) && (0...Self.maxResumes).contains(resumes) }

    var retryDelay: TimeInterval? {
        guard (1...delays.count).contains(failures) else { return nil }
        return delays[failures - 1]
    }
}

/// What a completed startup found, so that 60 seconds later it clears only that.
enum StartupRecoveryMark: Equatable {
    case record(UUID)
    /// The bytes of a record this version cannot read.
    case unreadable(Data)
}

/// One record for all mandatory-input failures. A different failing control cannot reset the budget.
/// The separate lock file survives atomic replacement of the record, including across processes; 1.0.0 locks the same
/// file. 1.0.0 named its record `startup-recovery.json` and rejects counts above 3, so this version writes another file
/// and removes 1.0.0's whenever it writes or clears its own.
/// Beside the record, `startup-recovery.log` keeps the latest events of every episode for bug reports. Clearing the
/// record leaves it. Each line starts with a tag of the boot and the seconds of system uptime the caller passes.
final class StartupRecoveryStore {
    static let historyLimit = 100
    /// Unique per boot, and says nothing about when the Mac started. "unknown" if the sysctl ever goes away, which makes
    /// records of every boot count as this boot's.
    static let currentBoot: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: bytes)
    }()
    let directory: URL
    let boot: String
    private var recordURL: URL { directory.appendingPathComponent("startup-recovery-2.json") }
    private var legacyRecordURL: URL { directory.appendingPathComponent("startup-recovery.json") }
    var historyURL: URL { directory.appendingPathComponent("startup-recovery.log") }
    private var bootTag: String { String(boot.lowercased().filter { $0 != "-" }.prefix(8)) }

    init(directory: URL, boot: String = StartupRecoveryStore.currentBoot) {
        self.directory = directory
        self.boot = boot
    }

    func recordFailure(_ control: String, at uptime: TimeInterval) throws -> StartupRecoveryRecord {
        try locked {
            let event = "failure ?: \(control)"
            var record = try read(logging: event, "window requested", at: uptime) ?? StartupRecoveryRecord(failures: 0, generation: UUID(), boot: boot)
            record.failures = min(record.maxFailures, record.failures + 1)
            record.generation = UUID()
            try write(record, logging: event, "window requested", at: uptime)
            let next = record.retryDelay.map { "restart in \(Int($0))s" } ?? "window requested"
            appendHistory("failure \(record.failures): \(control); \(next)", at: uptime)
            return record
        }
    }

    /// Spends one automatic resume, before the restart it allows, for the window of the failure that wrote `generation`.
    /// False when the record has changed since (another failure, or Try again), or when none is left.
    func recordResume(of generation: UUID, at uptime: TimeInterval) throws -> Bool {
        try locked {
            let event = "input works again"
            guard var record = try read(logging: event, "no restart", at: uptime) else {
                appendHistory("\(event); no restart: no record", at: uptime)
                return false
            }
            guard record.generation == generation, record.isAtWindow else {
                appendHistory("\(event); no restart: record changed", at: uptime)
                return false
            }
            guard record.canResume else {
                appendHistory("\(event); no restart: none left", at: uptime)
                return false
            }
            record.resumes += 1
            record.generation = UUID()
            try write(record, logging: event, "no restart", at: uptime)
            appendHistory("\(event); restart \(record.resumes) of \(StartupRecoveryRecord.maxResumes) granted", at: uptime)
            return true
        }
    }

    /// What a completed startup may clear later. Only a startup that follows a failure or Try again is logged.
    func recordStart(at uptime: TimeInterval) throws -> StartupRecoveryMark? {
        try locked {
            do {
                guard let record = try readUnlocked() else { return nil }
                appendHistory(record.failures == 0 ? "started after Try again" : "started after failure \(record.failures)", at: uptime)
                return .record(record.generation)
            } catch {
                let bytes = try Data(contentsOf: recordURL)
                appendHistory("started; record unreadable", at: uptime)
                return .unreadable(bytes)
            }
        }
    }

    func read() throws -> StartupRecoveryRecord? { try locked { try readUnlocked() } }

    func history() -> String? { try? String(contentsOf: historyURL, encoding: .utf8) }

    /// An older healthy instance must not erase a failure recorded by a newer instance, nor a newer unreadable record.
    func clear(_ mark: StartupRecoveryMark, at uptime: TimeInterval) throws {
        try locked {
            switch mark {
            case .record(let generation):
                guard try readUnlocked()?.generation == generation else { return }
                try remove()
            case .unreadable(let bytes):
                guard (try? Data(contentsOf: recordURL)) == bytes else { return }
                try remove()
                appendHistory("removed a record it could not read", at: uptime)
            }
        }
    }

    /// Starts an episode of its own, which a corrupt or unreadable record cannot stop since nothing is read.
    func retryManually(at uptime: TimeInterval) throws {
        try locked {
            let record = StartupRecoveryRecord(failures: 0, generation: UUID(), boot: boot, afterTryAgain: true)
            try write(record, logging: "Try again", "no restart", at: uptime)
            appendHistory("Try again", at: uptime)
        }
    }

    /// Best effort, like every log line.
    func note(_ event: String, at uptime: TimeInterval) { _ = try? locked { appendHistory(event, at: uptime) } }

    #if DEBUG
    /// QA starts each scenario from no record at all, not from a Try again.
    func resetForQa() throws { try locked { if FileManager.default.fileExists(atPath: recordURL.path) { try remove() } } }
    #endif

    private func read(logging event: String, _ outcome: String, at uptime: TimeInterval) throws -> StartupRecoveryRecord? {
        do { return try readUnlocked() } catch {
            appendHistory("\(event); record unreadable; \(outcome)", at: uptime)
            throw error
        }
    }

    private func write(_ record: StartupRecoveryRecord, logging event: String, _ outcome: String, at uptime: TimeInterval) throws {
        do { try JSONEncoder().encode(record).write(to: recordURL, options: .atomic) } catch {
            appendHistory("\(event); record unwritable; \(outcome)", at: uptime)
            throw error
        }
        removeLegacyRecord()
    }

    private func remove() throws {
        try FileManager.default.removeItem(at: recordURL)
        removeLegacyRecord()
    }

    /// A file only, best effort: `unlink` leaves a folder at that path, and whatever it holds, alone.
    private func removeLegacyRecord() { unlink(legacyRecordURL.path) }

    /// A record of another boot is no record: restarting the Mac ends the episode.
    private func readUnlocked() throws -> StartupRecoveryRecord? {
        guard FileManager.default.fileExists(atPath: recordURL.path) else { return nil }
        let record = try JSONDecoder().decode(StartupRecoveryRecord.self, from: Data(contentsOf: recordURL))
        guard record.boot == boot else { return nil }
        guard record.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return record
    }

    /// Best effort: the log never changes what the budget allows, so an error writing it is ignored, and a log that is
    /// not UTF-8 is replaced whole.
    private func appendHistory(_ event: String, at uptime: TimeInterval) {
        let previous = history()?.split(separator: "\n").map(String.init) ?? []
        let lines = (previous + ["boot \(bootTag) uptime \(Int(uptime))s: \(event)"]).suffix(Self.historyLimit)
        try? (lines.joined(separator: "\n") + "\n").write(to: historyURL, atomically: true, encoding: .utf8)
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(directory.appendingPathComponent("startup-recovery.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.posixError() }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            guard errno == EINTR else { throw Self.posixError() }
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    private static func posixError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

enum StartupRecoveryCheck: Equatable {
    case works
    case accessibilityNotGranted
    case tapRefused
}

enum StartupRecoveryNext: Equatable {
    case checkAgain
    case restart
    case stop
}

struct StartupRecoveryPolicy {
    static let stableInterval: TimeInterval = 60
    private(set) var failed = false
    private var readySince: TimeInterval?

    /// While the window is up: every 5 s for its first two minutes, then once a minute. A window that a restart after a
    /// check brought back first waits a minute per restart already spent, so that false passes spend the three over
    /// minutes, not seconds.
    static func checkDelay(after checks: Int, resumes: Int = 0) -> TimeInterval {
        if checks == 0, resumes > 0 { return 60 * TimeInterval(resumes) }
        return checks < 24 ? 5 : 60
    }

    /// After a failure: the timed restart's delay, or nil for the window; and whether that window checks. No record means
    /// it could not be read or written, which allows neither.
    static func afterFailure(_ record: StartupRecoveryRecord?) -> (delay: TimeInterval?, checks: Bool) {
        guard let record else { return (nil, false) }
        if let delay = record.retryDelay { return (delay, false) }
        return (nil, record.isAtWindow && record.canResume)
    }

    /// A window checks only while the record is still its own failure's, at the window with a restart left: another
    /// instance may have replaced, cleared or used it up. An unreadable record is none.
    static func stillChecks(_ record: StartupRecoveryRecord?, for generation: UUID) -> Bool {
        guard let record else { return false }
        return record.generation == generation && record.isAtWindow && record.canResume
    }

    /// Accessibility first; then, when a tap failed, whether WindowServer accepts one. A failure that is not a tap
    /// (Accessibility read as revoked) is checked by Accessibility alone.
    static func check(accessibility: () -> Bool, tap: (() -> Bool)?) -> StartupRecoveryCheck {
        guard accessibility() else { return .accessibilityNotGranted }
        guard let tap else { return .works }
        return tap() ? .works : .tapRefused
    }

    /// A check that passes restarts only if the store grants it; a refusal or an error ends the window's checks.
    static func afterCheck(_ check: StartupRecoveryCheck, resume: () throws -> Bool) -> StartupRecoveryNext {
        guard check == .works else { return .checkAgain }
        return (try? resume()) == true ? .restart : .stop
    }

    /// The log line for a failing check: the first one, and then only a change of reason.
    static func checkNote(_ check: StartupRecoveryCheck, after previous: StartupRecoveryCheck?) -> String? {
        guard check != previous else { return nil }
        switch check {
        case .works: return nil
        case .accessibilityNotGranted: return "check: accessibility not granted"
        case .tapRefused: return "check: tap refused"
        }
    }

    mutating func beginFailure() -> Bool {
        guard !failed else { return false }
        failed = true
        readySince = nil
        return true
    }

    mutating func becameReady(at uptime: TimeInterval) { if !failed { readySince = uptime } }

    func canClear(at uptime: TimeInterval) -> Bool {
        guard !failed, let readySince else { return false }
        return uptime - readySince >= Self.stableInterval
    }
}

/// Before startup, with a record of this boot on disk, Accessibility read as not granted may be a busy Mac's moment
/// rather than a revocation. Hold the permissions window back for up to 10 seconds, reading again once a second; then
/// request the window, but keep reading on the recovery window's cadence, since a grant can arrive with no TCC
/// notification. A read that says granted ends the wait, whether or not it began. One read is scheduled at a time. Owned by the permission-check
/// queue.
struct StartupRecoveryPermissionGrace {
    static let duration: TimeInterval = 10
    private var since: TimeInterval?
    private var over = false
    private var reads = 0
    private var readScheduled = false

    struct Decision: Equatable {
        var holdWindow = false
        var readAgainAfter: TimeInterval?
        var note: String?
    }

    /// For each permission check before startup that finds the permissions incomplete.
    mutating func decide(recovering: Bool, accessibilityGranted: Bool, at uptime: TimeInterval) -> Decision {
        guard recovering else { return Decision() }
        guard !accessibilityGranted else {
            readGranted()
            return Decision()
        }
        if over { return Decision(readAgainAfter: readOnCadence()) }
        guard let since else {
            since = uptime
            return Decision(holdWindow: true, readAgainAfter: read(after: 1),
                note: "before startup: accessibility not granted; permissions window held for up to 10s")
        }
        let left = Self.duration - (uptime - since)
        if left > 0 { return Decision(holdWindow: true, readAgainAfter: read(after: min(1, left))) }
        over = true
        return Decision(readAgainAfter: readOnCadence(),
            note: "before startup: accessibility still not granted after 10s; permissions window requested")
    }

    /// Accessibility read as granted, in any check before startup, also one that found the permissions complete and
    /// queued the start: the wait is over, so a later "not granted" requests the window at once.
    mutating func readGranted() { over = true }

    /// The scheduled read has started, so the next check may schedule another.
    mutating func readStarted() { readScheduled = false }

    private mutating func readOnCadence() -> TimeInterval? {
        guard let delay = read(after: StartupRecoveryPolicy.checkDelay(after: reads)) else { return nil }
        reads += 1
        return delay
    }

    private mutating func read(after delay: TimeInterval) -> TimeInterval? {
        guard !readScheduled else { return nil }
        readScheduled = true
        return delay
    }
}
