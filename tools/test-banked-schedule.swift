import Foundation
import ResetCore

@main struct ScheduleChecks {
    @MainActor static func main() async throws {
        // This clock advances only when instructed, except for the wall-timer test below.
        let origin = Date()
        var clock = origin
        var messages: [String] = []
        var readbacks = 0
        let scheduler = BankedAutoRedeemer(now: { clock }, redeem: { account, scope, card in
            precondition(account == "test-account" && scope == "test-workspace")
            switch card.id {
            case "used": return .reset
            case "retry": return .nothingToReset
            default: fatalError("Unexpected card submitted: \(card.id)")
            }
        }, report: { messages.append($0) }, refresh: { readbacks += 1 })
        func snapshot(_ id: String, _ seconds: TimeInterval) -> BankedResetSnapshot {
            .init(sampledAt: clock, accountKey: "test-account", cards: [
                .init(id: id, grantedAt: origin.addingTimeInterval(-3600), expiresAt: origin.addingTimeInterval(seconds))
            ])
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(50)) }
        scheduler.update(scope: nil, snapshot: snapshot("disabled", 30))
        scheduler.update(scope: "test-workspace", snapshot: snapshot("used", 660))
        try await settle()
        precondition(messages.isEmpty)
        clock = origin.addingTimeInterval(60)
        scheduler.schedule()
        scheduler.schedule()
        try await settle()
        precondition(readbacks == 1 && messages.count == 2 && messages.last == "已自动兑换重置卡。")
        scheduler.update(scope: "test-workspace", snapshot: snapshot("used", 660))
        try await settle()
        precondition(messages.count == 2)
        scheduler.update(scope: "test-workspace", snapshot: snapshot("retry", 300))
        try await settle()
        precondition(messages.count == 4 && readbacks == 1)
        clock = clock.addingTimeInterval(59)
        scheduler.schedule()
        try await settle()
        precondition(messages.count == 4)
        clock = clock.addingTimeInterval(1)
        scheduler.schedule()
        try await settle()
        precondition(messages.count == 6)
        clock = origin.addingTimeInterval(300)
        scheduler.schedule()
        scheduler.update(scope: "test-workspace", snapshot: snapshot("expired", 300))
        try await settle()
        precondition(messages.count == 6)
        var fired = 0
        let timer = BankedAutoRedeemer(redeem: { _,_,card in
            precondition(card.id == "timer")
            return .alreadyRedeemed
        }, report: { _ in }, refresh: { fired += 1 })
        let dueSoon = BankedResetSnapshot(sampledAt: .now, accountKey: "test-account", cards: [
            .init(id: "timer", grantedAt: origin, expiresAt: Date().addingTimeInterval(600.3))
        ])
        timer.update(scope: "test-workspace", snapshot: dueSoon)
        try await settle()
        precondition(fired == 0)
        for _ in 0..<60 where fired == 0 { try await settle() }
        precondition(fired == 1)
        let cancelled = BankedAutoRedeemer(redeem: { _,_,_ in fatalError("Opt-out must disarm timer") },
                                          report: { _ in }, refresh: {})
        cancelled.update(scope: "test-workspace", snapshot: .init(sampledAt: .now, accountKey: "test-account", cards: [
            .init(id: "disabled", grantedAt: origin, expiresAt: Date().addingTimeInterval(600.1))
        ]))
        cancelled.update(scope: nil, snapshot: nil)
        try await Task.sleep(for: .milliseconds(200))
        print("PASS: wall timer, opt-out, wake within window, boundary, retry cooldown, duplicate and expiry guards")
    }
}
