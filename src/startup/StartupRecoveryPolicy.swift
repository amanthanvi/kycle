import Foundation
import Darwin

struct StartupRecoveryRecord: Codable, Equatable {
    /// One delay per timed restart; the failure after the last one shows the window.
    static let restartDelays: [TimeInterval] = [1, 3, 5, 10, 20, 30]
    static let maxFailures = restartDelays.count + 1
    static let maxResumes = 3
    var failures: Int
    var resumes = 0
    var generation: UUID

    var retryDelay: TimeInterval? {
        guard (1...Self.restartDelays.count).contains(failures) else { return nil }
        return Self.restartDelays[failures - 1]
    }

    var canResume: Bool { resumes < Self.maxResumes }
}

extension StartupRecoveryRecord {
    /// A record written before automatic resumes existed has no `resumes`, so it has used none.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        failures = try container.decode(Int.self, forKey: .failures)
        resumes = try container.decodeIfPresent(Int.self, forKey: .resumes) ?? 0
        generation = try container.decode(UUID.self, forKey: .generation)
    }
}

/// One record for all mandatory-input failures. A different failing control cannot reset the budget.
/// The separate lock file survives atomic replacement of the record, including across processes.
/// Beside the record, `startup-recovery.log` keeps the latest events of every episode for bug reports. Clearing the
/// record leaves it. Each line starts with the seconds of system uptime the caller passes.
final class StartupRecoveryStore {
    static let historyLimit = 100
    let directory: URL
    private var recordURL: URL { directory.appendingPathComponent("startup-recovery.json") }
    var historyURL: URL { directory.appendingPathComponent("startup-recovery.log") }

    init(directory: URL) { self.directory = directory }

    func recordFailure(_ control: String, at uptime: TimeInterval) throws -> StartupRecoveryRecord {
        try locked {
            let previous = try readUnlocked()
            let failures = min(StartupRecoveryRecord.maxFailures, (previous?.failures ?? 0) + 1)
            let record = StartupRecoveryRecord(failures: failures, resumes: previous?.resumes ?? 0, generation: UUID())
            try write(record)
            let next = record.retryDelay.map { "restart in \(Int($0))s" } ?? "window shown"
            appendHistory("failure \(failures): \(control); \(next)", at: uptime)
            return record
        }
    }

    /// Spends one automatic resume of the episode, before the restart it allows. False when none is left, or when
    /// there is no failure to resume from.
    func recordResume(at uptime: TimeInterval) throws -> Bool {
        try locked {
            guard var record = try readUnlocked(), record.canResume else { return false }
            record.resumes += 1
            record.generation = UUID()
            try write(record)
            appendHistory("input works again; restart \(record.resumes) of \(StartupRecoveryRecord.maxResumes)", at: uptime)
            return true
        }
    }

    /// The record a completed startup may clear later. Only a startup that follows a failure is logged.
    func recordStart(at uptime: TimeInterval) throws -> StartupRecoveryRecord? {
        try locked {
            guard let record = try readUnlocked() else { return nil }
            appendHistory("started after failure \(record.failures)", at: uptime)
            return record
        }
    }

    func read() throws -> StartupRecoveryRecord? { try locked { try readUnlocked() } }

    func history() -> String? { try? String(contentsOf: historyURL, encoding: .utf8) }

    /// An older healthy instance must not erase a failure recorded by a newer instance.
    func clear(ifUnchanged generation: UUID) throws {
        try locked {
            guard try readUnlocked()?.generation == generation else { return }
            try FileManager.default.removeItem(at: recordURL)
        }
    }

    func retryManually(at uptime: TimeInterval) throws {
        try locked {
            if FileManager.default.fileExists(atPath: recordURL.path) { try FileManager.default.removeItem(at: recordURL) }
            appendHistory("Try again", at: uptime)
        }
    }

    private func write(_ record: StartupRecoveryRecord) throws {
        try JSONEncoder().encode(record).write(to: recordURL, options: .atomic)
    }

    /// Best effort: the log never changes what the budget allows, so an error writing it is ignored.
    private func appendHistory(_ event: String, at uptime: TimeInterval) {
        let previous = history()?.split(separator: "\n").map(String.init) ?? []
        let lines = (previous + ["uptime \(Int(uptime))s: \(event)"]).suffix(Self.historyLimit)
        try? (lines.joined(separator: "\n") + "\n").write(to: historyURL, atomically: true, encoding: .utf8)
    }

    private func readUnlocked() throws -> StartupRecoveryRecord? {
        guard FileManager.default.fileExists(atPath: recordURL.path) else { return nil }
        let record = try JSONDecoder().decode(StartupRecoveryRecord.self, from: Data(contentsOf: recordURL))
        guard (1...StartupRecoveryRecord.maxFailures).contains(record.failures),
              (0...StartupRecoveryRecord.maxResumes).contains(record.resumes) else { throw CocoaError(.fileReadCorruptFile) }
        return record
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(directory.appendingPathComponent("startup-recovery.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw POSIXError(.EIO) }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}

struct StartupRecoveryPolicy {
    static let stableInterval: TimeInterval = 60
    private(set) var failed = false
    private var readySince: TimeInterval?

    /// While the window is up: every 5 s for its first two minutes, then once a minute.
    static func checkDelay(after checks: Int) -> TimeInterval { checks < 24 ? 5 : 60 }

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
