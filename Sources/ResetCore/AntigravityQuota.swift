import Foundation

/// Antigravity 返回的共享额度窗口；没有读数的窗口不当作已用尽。
public struct AntigravityQuota: Identifiable, Equatable, Sendable {
    public let id: String
    public let group: String
    public let label: String
    public let window: String?
    public let remainingPercent: Double?
    public let resetsAt: Date?
    public let disabled: Bool

    public init(id: String, group: String, label: String, window: String?, remainingPercent: Double?, resetsAt: Date?, disabled: Bool = false) {
        self.id = id
        self.group = group
        self.label = label
        self.window = window
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
        self.disabled = disabled
    }

    public var alertLevel: Int? {
        guard !disabled, let remainingPercent else { return nil }
        if remainingPercent == 0 { return 2 }
        return remainingPercent <= 20 ? 1 : 0
    }
}

/// 仅解码额度摘要，忽略账户资料和其他服务字段。
public struct AntigravityQuotaSnapshot: Sendable {
    public let sampledAt: Date
    public let quotas: [AntigravityQuota]

    public init(sampledAt: Date, quotas: [AntigravityQuota]) {
        self.sampledAt = sampledAt
        self.quotas = quotas
    }

    public init(data: Data, sampledAt: Date = .now) throws {
        struct Bucket: Decodable {
            let bucketId: String?
            let id: String?
            let displayName: String?
            let name: String?
            let window: String?
            let remainingFraction: Double?
            let resetTime: String?
            let disabled: Bool?
        }
        struct Group: Decodable {
            let displayName: String?
            let name: String?
            let buckets: [Bucket]
        }
        struct Summary: Decodable { let groups: [Group] }
        struct Desktop: Decodable { let response: Summary }
        struct Command: Decodable { let name: String; let data: Summary }
        struct Envelope: Decodable { let status: String?; let command: Command? }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let envelope = try decoder.decode(Envelope.self, from: data)
        let summary: Summary
        if let command = envelope.command {
            guard command.name == "usage", envelope.status == "SUCCESS" else { throw AntigravityQuotaError.noWindows }
            summary = command.data
        } else {
            summary = try decoder.decode(Desktop.self, from: data).response
        }
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let wholeSeconds = ISO8601DateFormatter()
        var ids = Set<String>()
        let quotas = summary.groups.flatMap { group in
            group.buckets.compactMap { bucket -> AntigravityQuota? in
                guard let id = bucket.bucketId ?? bucket.id, !id.isEmpty,
                      let groupName = group.displayName ?? group.name, !groupName.isEmpty,
                      ids.insert(id).inserted else { return nil }
                let disabled = bucket.disabled == true
                let percent = bucket.remainingFraction.flatMap { value in
                    (0...1).contains(value) && !disabled ? value * 100 : nil
                }
                let reset = bucket.resetTime.flatMap { dates.date(from: $0) ?? wholeSeconds.date(from: $0) }
                // At full quota agy can report "now + 5h" on every poll. This is not a fixed deadline.
                let floating = envelope.command != nil && bucket.window == "5h" && percent == 100
                    && reset.map { abs($0.timeIntervalSince(sampledAt) - 18_000) < 60 } == true
                return AntigravityQuota(id: id, group: groupName, label: bucket.displayName ?? bucket.name ?? id,
                    window: bucket.window, remainingPercent: percent, resetsAt: floating ? nil : reset,
                    disabled: disabled)
            }
        }
        guard !quotas.isEmpty else { throw AntigravityQuotaError.noWindows }
        self.sampledAt = sampledAt
        self.quotas = quotas
    }
}

public enum AntigravityQuotaError: Error { case noWindows }

/// 按窗口和周期去重，低额度升级为用尽时仍可提醒。
public struct AntigravityAlertLedger {
    private struct Entry {
        var level: Int
        var reset: Date?
    }
    private var entries: [String: Entry] = [:]
    public init() {}

    public mutating func update(_ snapshot: AntigravityQuotaSnapshot, now: Date) -> [AntigravityQuota] {
        guard now >= snapshot.sampledAt, now.timeIntervalSince(snapshot.sampledAt) <= 600 else { return [] }
        entries = entries.filter { key, _ in snapshot.quotas.contains { $0.id == key } }
        return snapshot.quotas.filter { quota in
            guard let level = quota.alertLevel, quota.resetsAt.map({ $0 > now }) != false else { return false }
            let prior = entries[quota.id]
            let newCycle = prior?.reset.map { $0 <= now } == true
            let previousLevel = newCycle ? 0 : prior?.level ?? 0
            entries[quota.id] = Entry(level: level == 0 ? 0 : max(level, previousLevel),
                                      reset: level == 0 || previousLevel == 0 ? quota.resetsAt : prior?.reset ?? quota.resetsAt)
            return level > previousLevel
        }
    }
}
