import Foundation
import ResetCore

/// The timer follows the card's wall-clock deadline. A new account or opt-out cancels
/// both a pending timer and any preflight running on the app-server connection.
@MainActor
final class BankedAutoRedeemer {
    typealias Redeem = @Sendable (String, String, BankedResetCard) throws -> CodexAppServerRedemptionOutcome
    private let redeem: Redeem
    private let report: (String) -> Void
    private let refresh: () -> Void
    private let now: () -> Date
    private var scope: String?
    private var accountKey: String?
    private var cards: [BankedResetCard] = []
    private var retryAfter: [String: Date] = [:]
    private var timer: DispatchSourceTimer?
    private var operation: Task<CodexAppServerRedemptionOutcome, Error>?
    private var generation = 0

    init(now: @escaping () -> Date = { .now },
         redeem: @escaping Redeem = { try CodexAppServerClient().redeemExpiringCard(accountKey: $0, scope: $1, card: $2) },
         report: @escaping (String) -> Void, refresh: @escaping () -> Void) {
        self.now = now
        self.redeem = redeem
        self.report = report
        self.refresh = refresh
    }

    func update(scope: String?, snapshot: BankedResetSnapshot?) {
        if self.scope != scope || accountKey != snapshot?.accountKey {
            generation += 1
            operation?.cancel()
            operation = nil
            retryAfter.removeAll()
        }
        self.scope = scope
        accountKey = snapshot?.accountKey
        cards = snapshot?.cards ?? []
        retryAfter = retryAfter.filter { $0.value > now() }
        schedule()
    }

    func schedule() {
        timer?.cancel()
        timer = nil
        let time = now()
        guard operation == nil, let scope, let accountKey else { return }
        let candidates = cards.compactMap { card -> (BankedResetCard, Date)? in
            let start = max(card.expiresAt.addingTimeInterval(-600), retryAfter[card.id] ?? .distantPast)
            guard max(start, time) < card.expiresAt else { return nil }
            return (card, start)
        }
        guard let (card, start) = candidates.min(by: { $0.1 < $1.1 }) else { return }
        if start > time {
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(wallDeadline: .now() + start.timeIntervalSince(time))
            timer.setEventHandler { [weak self] in self?.schedule() }
            self.timer = timer
            timer.resume()
            return
        }

        let generation = self.generation
        report("正在核对并兑换即将到期的重置卡…")
        let operation = Task.detached { [redeem] in try redeem(accountKey, scope, card) }
        self.operation = operation
        Task {
            let result = await operation.result
            guard generation == self.generation else { return }
            self.operation = nil
            let retry = now().addingTimeInterval(60)
            switch result {
            case .success(.reset), .success(.alreadyRedeemed):
                retryAfter[card.id] = card.expiresAt
                if case .success(.reset) = result { report("已自动兑换重置卡。") }
                else { report("这张重置卡已兑换。") }
                refresh()
            case .success(.nothingToReset):
                retryAfter[card.id] = retry
                report("当前额度不符合兑换条件，将在到期前重试。")
            case .success(.noCredit), .success(.unavailable):
                retryAfter[card.id] = retry
                report("未找到可兑换的目标卡。")
                refresh()
            case .failure:
                retryAfter[card.id] = retry
                report("自动兑换未获确认，将在到期前重试。")
            }
            schedule()
        }
    }
}
