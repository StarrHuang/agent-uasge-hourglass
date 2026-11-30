import Foundation
import ResetCore

/// 一行对应一个服务自己的额度窗口，所有百分比均以该窗口为分母。
struct SubscriptionRow: Identifiable, Sendable {
    let provider: String
    let key: UsageRhythmSeriesKey
    let label: String
    let point: UsageRhythmPoint
    let forecast: UsageRhythmProjection
    var id: UsageRhythmSeriesKey { key }

    /// 不让不足一个百分点的缺口舍入成零。
    static func points(_ value: Double) -> String {
        if value > 0 && value < 0.1 { return "<0.1" }
        return value.formatted(.number.locale(AppLanguage.locale).precision(.fractionLength(0...1)))
    }

    var outlook: String {
        if point.remainingPercent == 0 { return L("额度已用完，等账户重置") }
        if let reset = point.resetsAt, reset <= point.sampledAt { return L("重置时间已到，等待新读数。") }
        guard let burn = forecast.expectedBurnPercent,
              let left = forecast.remainingAtDeadlinePercent, let deficit = forecast.deficitPercent else {
            return L("时段样本不足，暂不预测")
        }
        let result = deficit > 0
            ? L("预计缺 {{0}} 个百分点", Self.points(deficit))
            : L("预计剩 {{0}}%", Self.points(left))
        return L("预计用 {{0}} 个百分点 · {{1}}", Self.points(burn), result)
            + (forecast.state == .qualified ? L("（粗估）") : "")
    }
}

struct SubscriptionReport: Sendable {
    let generatedAt: Date
    let rows: [SubscriptionRow]
    static let providers = ["Codex", "Antigravity", "Claude"]

    /// 通知仅列出每个服务最可能不足的窗口；点击后可查看完整列表。
    func summary(at delivery: Date) -> String {
        Self.providers.map { provider in
            let candidates = rows.filter {
                $0.provider == provider && ($0.point.resetsAt.map { $0 > delivery } ?? true)
            }
            let representative = candidates.sorted { a, b in
                let aRisk = a.forecast.deficitPercent ?? 0, bRisk = b.forecast.deficitPercent ?? 0
                if aRisk != bRisk { return aRisk > bRisk }
                return a.point.remainingPercent < b.point.remainingPercent
            }.first
            guard let row = representative else { return provider + " · " + L("尚无有效读数") }
            return "\(provider) · \(row.label) · " + L("剩余 {{0}}", SubscriptionRow.points(row.point.remainingPercent) + "%") + " · " + row.outlook
        }.joined(separator: "\n")
    }

    static func claudeMessage(_ error: Error) -> String {
        switch error as? ClaudeSubscriptionClient.Failure {
        case .noSample: return L("等待 Claude Code 订阅会话的首个额度读数。")
        case .staleSample: return L("Claude 的最近读数已过期，等待订阅会话更新。")
        case .expiredSample: return L("重置时间已到，等待新读数。")
        case .invalidStatusLine: return L("Claude Code 尚未返回有效订阅窗口。")
        case .settingsChanged: return L("Claude 设置刚有变更，请重新连接。")
        case .malformedSettings, .unsupportedStatusLine: return L("无法连接现有 Claude 状态栏，请检查 Claude Code 设置。")
        default: return error.localizedDescription
        }
    }

    static func localStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "MM/dd HH:mm zzz"
        return formatter.string(from: date)
    }
}

/// 九个按 UTC 日轮换的文件。写入当天的实测点，历史上限固定；相同的 Claude 缓存不会重复采样。
actor SubscriptionHistory {
    struct Record: Codable, Sendable {
        let key: UsageRhythmSeriesKey
        let point: UsageRhythmPoint
    }

    private let directory: URL
    private var days: [Int: [Record]]?
    init(directory: URL = URL.applicationSupportDirectory.appending(path: "CodexReset/SubscriptionRhythm")) {
        self.directory = directory
    }
    private func slot(for date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 86400)) % 9 }

    func record(_ incoming: [Record], now: Date) throws -> [UsageRhythmSeriesKey: [UsageRhythmPoint]] {
        let minimum = now.addingTimeInterval(-8 * 86400)
        if days == nil {
            var loaded = [Int: [Record]]()
            for index in 0..<9 {
                let url = directory.appending(path: "\(index).json")
                if FileManager.default.fileExists(atPath: url.path) {
                    loaded[index] = try JSONDecoder().decode([Record].self, from: Data(contentsOf: url))
                        .filter { $0.point.sampledAt >= minimum }
                }
            }
            days = loaded
        }
        for (slot, additions) in Dictionary(grouping: incoming, by: { slot(for: $0.point.sampledAt) }) {
            var records = (days?[slot] ?? []).filter { $0.point.sampledAt >= minimum }
            var changed = false
            for item in additions where item.point.sampledAt >= minimum && item.point.sampledAt <= now {
                if let last = records.last(where: { $0.key == item.key }), last.point.sampledAt >= item.point.sampledAt { continue }
                records.append(item)
                changed = true
            }
            guard changed else { continue }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(records).write(to: directory.appending(path: "\(slot).json"), options: .atomic)
            days?[slot] = records
        }
        let selected = Set(incoming.map(\.key))
        let records = (days ?? [:]).values.joined().filter { selected.contains($0.key) && $0.point.sampledAt >= minimum }
        return Dictionary(grouping: records, by: \.key).mapValues { $0.map(\.point) }
    }
}
