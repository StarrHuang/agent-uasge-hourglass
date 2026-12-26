import Foundation
import ResetCore

/// Local receipt for the last attempt. Keys are scoped to the signed-in account and workspace.
struct BankedRedemptionReceipt: Codable, Equatable, Sendable {
    enum State: String, Codable {
        case checking, reset, alreadyRedeemed, ineligible, missing, unconfirmed
    }
    let state: State
    let checkedAt: Date
    let expiresAt: Date

    var applied: Bool { state == .reset || state == .alreadyRedeemed }

    func messageKey(at time: Date) -> String {
        if !applied && time >= expiresAt { return "重置卡已到期，未确认兑换成功。" }
        switch state {
        case .checking: return "正在核对并兑换即将到期的重置卡…"
        case .reset: return "已自动兑换重置卡。"
        case .alreadyRedeemed: return "这张重置卡已兑换。"
        case .ineligible: return "当前额度不符合兑换条件。"
        case .missing: return "未找到可兑换的目标卡。"
        case .unconfirmed: return "自动兑换未获确认。"
        }
    }
}

/// The timer follows the card's wall-clock deadline. A new account or opt-out cancels
/// both a pending timer and any preflight running on the app-server connection.
@MainActor
final class BankedAutoRedeemer {
    typealias Redeem = @Sendable (String, String, BankedResetCard) throws -> CodexAppServerRedemptionOutcome
    private let redeem: Redeem
    private let report: (BankedRedemptionReceipt) -> Void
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
         report: @escaping (BankedRedemptionReceipt) -> Void, refresh: @escaping () -> Void) {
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
        report(.init(state: .checking, checkedAt: time, expiresAt: card.expiresAt))
        let operation = Task.detached { [redeem] in try redeem(accountKey, scope, card) }
        self.operation = operation
        Task {
            let result = await operation.result
            guard generation == self.generation else { return }
            self.operation = nil
            let finished = now()
            let state: BankedRedemptionReceipt.State
            switch result {
            case .success(.reset): state = .reset
            case .success(.alreadyRedeemed): state = .alreadyRedeemed
            case .success(.nothingToReset): state = .ineligible
            case .success(.noCredit), .success(.unavailable): state = .missing
            case .failure: state = .unconfirmed
            }
            let receipt = BankedRedemptionReceipt(state: state, checkedAt: finished, expiresAt: card.expiresAt)
            // Leave a final check near expiry if opening the app late or a request timed out.
            let secondsLeft = card.expiresAt.timeIntervalSince(finished)
            let retryDelay = secondsLeft > 20 ? min(60, secondsLeft - 15) : 60
            retryAfter[card.id] = receipt.applied ? card.expiresAt : finished.addingTimeInterval(retryDelay)
            report(receipt)
            if receipt.applied || state == .missing || state == .unconfirmed { refresh() }
            schedule()
        }
    }
}
