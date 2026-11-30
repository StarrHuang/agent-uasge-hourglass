import Foundation
import ResetCore

@main
struct AntigravityChecks {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let iso = ISO8601DateFormatter()
        func snapshot(_ fraction: Double?, at: Date = now, reset: Date? = nil, disabled: Bool = false) throws -> AntigravityQuotaSnapshot {
            var bucket: [String: Any] = [
                "bucketId": "gemini-5h", "displayName": "Five Hour Limit Remaining",
                "window": "5h", "disabled": disabled,
            ]
            if let fraction { bucket["remainingFraction"] = fraction }
            if let reset { bucket["resetTime"] = iso.string(from: reset) }
            let data = try JSONSerialization.data(withJSONObject: [
                "response": ["groups": [["displayName": "Gemini Models", "buckets": [bucket]]]]
            ])
            return try AntigravityQuotaSnapshot(data: data, sampledAt: at)
        }
        var ledger = AntigravityAlertLedger()
        let reset = now.addingTimeInterval(120)
        let low = try snapshot(0.2, reset: reset)
        let unknown = try snapshot(nil, reset: reset)
        let disabled = try snapshot(0, reset: reset, disabled: true)
        let invalid = try snapshot(1.1, reset: reset)
        let empty = try snapshot(0, reset: reset)
        let healthy = try snapshot(0.21, reset: reset)
        precondition(low.quotas.first?.remainingPercent == 20 && low.quotas.first?.resetsAt == reset)
        precondition(ledger.update(healthy, now: now).isEmpty)
        precondition(ledger.update(unknown, now: now).isEmpty && unknown.quotas[0].remainingPercent == nil)
        precondition(ledger.update(disabled, now: now).isEmpty && disabled.quotas[0].remainingPercent == nil)
        precondition(ledger.update(invalid, now: now).isEmpty && invalid.quotas[0].remainingPercent == nil)
        precondition(ledger.update(low, now: now).count == 1)
        precondition(ledger.update(low, now: now).isEmpty)
        precondition(ledger.update(empty, now: now).count == 1)
        precondition(ledger.update(low, now: now).isEmpty)
        precondition(ledger.update(empty, now: reset).isEmpty)
        let next = try snapshot(0.1, at: reset, reset: reset.addingTimeInterval(300))
        precondition(ledger.update(next, now: reset).count == 1)
        let stale = try snapshot(0, reset: now.addingTimeInterval(3600))
        precondition(ledger.update(stale, now: now.addingTimeInterval(601)).isEmpty)
        print("PASS: Antigravity quota fields, unknown/disabled gates, threshold, escalation, deduplication and reset boundaries")
    }
}
