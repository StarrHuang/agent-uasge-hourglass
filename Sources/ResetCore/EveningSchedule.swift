import Foundation

/// 以用户所在地的民用日期标识日报。日历负责处理夏令时和跨月边界。
public struct EveningSchedule: Equatable, Sendable {
    public let dueToday: Bool
    public let todayID: String
    public let nextID: String
    public let nextDate: Date

    public init(now: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tonight = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now)!
        dueToday = now >= tonight
        nextDate = dueToday ? calendar.nextDate(after: now, matching: DateComponents(hour: 22, minute: 0, second: 0),
                                                matchingPolicy: .nextTime)! : tonight
        func identifier(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "usage-evening-%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        todayID = identifier(now)
        nextID = identifier(nextDate)
    }
}
