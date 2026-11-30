import Foundation

public enum ResetTimeDisplay {
    /// Formats absolute instants in the device's current time zone, including DST.
    public static func local(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.autoupdatingCurrent
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "M月d日 HH:mm zzz"
        return formatter.string(from: date)
    }

    /// Kept for source compatibility; timestamps are displayed in the device's zone.
    public static func shanghai(_ date: Date) -> String {
        local(date)
    }
    public static func remaining(until deadline: Date, now: Date) -> String {
        let interval = deadline.timeIntervalSince(now)
        if interval <= 0 { return "目标已到，等待确认" }
        let seconds = Int(interval)
        if seconds < 60 { return "不到1分钟" }
        let days = seconds / 86400, hours = seconds % 86400 / 3600, minutes = seconds % 3600 / 60
        return (days > 0 ? "\(days)天" : "") + (hours > 0 ? "\(hours)小时" : "") + "\(minutes)分"
    }
}
