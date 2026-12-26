import Foundation
import ResetCore

/// A Gemini task draws on both windows. Never add their percentages or recommend
/// extra work when the other window is low, exhausted, stale or forecast short.
struct GeminiOpportunity: Equatable {
    let window: String
    let deadline: Date
    let remaining: Double
    let projected: Double?
    let targetPerHour: Double

    static func evaluate(snapshot: AntigravityQuotaSnapshot, rows: [SubscriptionRow], now: Date) -> Self? {
        guard (0...600).contains(now.timeIntervalSince(snapshot.sampledAt)) else { return nil }
        let gemini = snapshot.quotas.filter { $0.id.hasPrefix("gemini-") }
        guard gemini.contains(where: { $0.window == "5h" }),
              gemini.contains(where: { $0.window == "weekly" || $0.window == "7d" }) else { return nil }
        var options: [Self] = []
        for quota in gemini {
            guard !quota.disabled, let remaining = quota.remainingPercent, remaining > 20,
                  quota.resetsAt.map({ $0 > now }) != false else { return nil }
            let row = rows.first { $0.provider == "Antigravity" && $0.key.window == quota.id &&
                $0.point.sampledAt == snapshot.sampledAt }
            if row?.forecast.deadlineStatus == .short { return nil }
            guard let deadline = quota.resetsAt, let window = quota.window else { continue }
            let hours = deadline.timeIntervalSince(now) / 3600
            guard hours <= (window == "5h" ? 1.5 : 48) else { continue }
            let projected = row?.forecast.remainingAtDeadlinePercent
            guard projected.map({ $0 >= 15 }) ?? (remaining >= 50) else { continue }
            options.append(Self(window: window, deadline: deadline, remaining: remaining,
                                projected: projected, targetPerHour: remaining / hours))
        }
        return options.min { $0.deadline < $1.deadline }
    }

    var summary: String {
        let label = window == "5h" ? L("5 小时额度") : L("每周额度")
        let estimate = projected.map { L("预计剩 {{0}}%", SubscriptionRow.points($0)) }
            ?? L("当前剩余 {{0}}%", SubscriptionRow.points(remaining))
        return "Gemini · " + label + " · " + estimate
    }

    var detail: String {
        L("{{0}} 重置。用完本窗口需平均每小时消耗 {{1}} 个百分点。可先复核一段未完成的会话。",
          SubscriptionReport.localStamp(deadline), SubscriptionRow.points(targetPerHour))
    }
}
