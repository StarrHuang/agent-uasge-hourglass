import Foundation
import ResetCore
@preconcurrency import UserNotifications

/// 系统托管下一次 22:00 通知。刷新只更新同一日期的内容；晚开机时按日补发一次。
@MainActor
final class EveningNotification: ObservableObject {
    static let thread = "usage-evening"
    private let defaults: UserDefaults
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "eveningQuotaEnabled")
            if !enabled {
                if let id = defaults.string(forKey: "eveningQuotaPending") {
                    let plan = EveningSchedule(now: .now, timeZone: .current)
                    if plan.dueToday && id == plan.todayID { defaults.set(id, forKey: "eveningQuotaHandled") }
                    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
                }
                defaults.removeObject(forKey: "eveningQuotaPending")
                nextDate = nil
                issue = nil
            }
        }
    }
    @Published private(set) var nextDate: Date?
    @Published private(set) var issue: String?
    private var scheduling = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "eveningQuotaEnabled") as? Bool ?? true
    }

    func schedule(report: SubscriptionReport, now: Date = .now, timeZone: TimeZone = .autoupdatingCurrent) async {
        guard enabled, !scheduling else { return }
        scheduling = true
        defer { scheduling = false }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard enabled else { return }
        guard [.authorized, .provisional].contains(settings.authorizationStatus) else {
            issue = L("请允许系统通知，以接收晚间额度报告。")
            nextDate = nil
            return
        }
        let plan = EveningSchedule(now: now, timeZone: timeZone)
        let old = defaults.string(forKey: "eveningQuotaPending")
        do {
            if plan.dueToday, defaults.string(forKey: "eveningQuotaHandled") != plan.todayID {
                // 预排请求到点后由系统送达，即使用户已清除通知也不会再发一次。
                if old != plan.todayID {
                    let live = await center.deliveredNotifications()
                    guard enabled else { return }
                    if !live.contains(where: { $0.request.identifier == plan.todayID }) {
                        try await center.add(.init(identifier: plan.todayID, content: content(report, delivery: now), trigger: nil))
                    }
                }
                defaults.set(plan.todayID, forKey: "eveningQuotaHandled")
            }
            guard enabled else { return }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.nextDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try await center.add(.init(identifier: plan.nextID, content: content(report, delivery: plan.nextDate), trigger: trigger))
            guard enabled else {
                center.removePendingNotificationRequests(withIdentifiers: [plan.nextID])
                return
            }
            if let old, old != plan.todayID, old != plan.nextID {
                center.removePendingNotificationRequests(withIdentifiers: [old])
            }
            let pending = await center.pendingNotificationRequests()
            guard enabled else { return }
            let confirmed = pending.first { $0.identifier == plan.nextID }?.trigger as? UNCalendarNotificationTrigger
            nextDate = confirmed?.nextTriggerDate()
            if nextDate != nil { defaults.set(plan.nextID, forKey: "eveningQuotaPending") }
            issue = nextDate == nil ? L("未能确认系统已排期，将在刷新时重试。") : nil
        } catch {
            nextDate = nil
            issue = error.localizedDescription
        }
    }

    private func content(_ report: SubscriptionReport, delivery: Date) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = L("晚间额度报告")
        content.subtitle = L("读数截至 {{0}}", SubscriptionReport.localStamp(report.generatedAt))
        content.body = report.summary(at: delivery)
        content.threadIdentifier = Self.thread
        content.sound = .default
        return content
    }
}
