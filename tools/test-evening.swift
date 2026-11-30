import Foundation
import ResetCore
@testable import ResetApp

@main struct EveningChecks {
    static func main() async throws {
        func check(_ pass: Bool, _ message: String) {
            guard pass else { fatalError(message) }
        }
        let iso = ISO8601DateFormatter()
        func d(_ text: String) -> Date { iso.date(from: text)! }
        let ny = TimeZone(identifier: "America/New_York")!
        let sh = TimeZone(identifier: "Asia/Shanghai")!
        let now = d("2026-03-08T01:00:00Z")
        let before = EveningSchedule(now: now, timeZone: ny)
        check(!before.dueToday && before.nextDate == d("2026-03-08T03:00:00Z"), "New York schedules tonight")
        let due = EveningSchedule(now: before.nextDate, timeZone: ny)
        check(due.dueToday && due.todayID == before.nextID && due.nextDate == d("2026-03-09T02:00:00Z"), "spring forward")
        let fall = EveningSchedule(now: d("2026-11-01T02:00:00Z"), timeZone: ny)
        check(fall.nextDate == d("2026-11-02T03:00:00Z"), "fall back")
        let moved = EveningSchedule(now: now, timeZone: sh)
        check(moved.nextDate == d("2026-03-08T14:00:00Z") && !moved.dueToday, "timezone follows device")
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = SubscriptionHistory(directory: dir)
        let reset = now.addingTimeInterval(7200)
        let first = UsageRhythmPoint(sampledAt: now, remainingPercent: 25, resetsAt: reset)
        let key = UsageRhythmSeriesKey(provider: "Claude", account: "fixture-one", window: "5h")
        let other = UsageRhythmSeriesKey(provider: "Claude", account: "fixture-two", window: "5h")
        let input = SubscriptionHistory.Record(key: key, point: first)
        _ = try await store.record([input, .init(key: other, point: first)], now: now)
        let data = try await SubscriptionHistory(directory: dir).record([input], now: now)
        check(data.count == 1 && data[key]?.count == 1, "persisted scopes isolated and cached samples deduplicated")
        let forecast = UsageRhythm.evaluate(series: .init(key: key, points: [first]), now: now, deadline: reset, timeZone: ny)
        let row = SubscriptionRow(provider: "Claude", key: key, label: "5h", point: first, forecast: forecast)
        let report = SubscriptionReport(generatedAt: now, rows: [row])
        check(report.summary(at: now).contains("25%") && report.summary(at: now).contains(L("时段样本不足，暂不预测")), "cold-start report contains only real reading")
        check(!report.summary(at: reset).contains("25%"), "pre-scheduled report cannot present an expired cycle")
        let titles = ["zh-Hans": "晚间额度报告", "en": "Evening quota report", "ja": "夜のクォータレポート", "ko": "저녁 할당량 보고서"]
        check(titles[AppLanguage.identifier] == L("晚间额度报告"), "localized evening notification title")
        print("PASS: \(AppLanguage.identifier) evening local dates, DST, per-day identity, persistence, account isolation, cold start and expiry")
    }
}
