import Foundation
import ResetCore

private enum HarnessFailure: Error { case assertion(String) }

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw HarnessFailure.assertion(message) }
}

private func close(_ actual: Double?, _ expected: Double, tolerance: Double = 0.0001) -> Bool {
    guard let actual else { return false }
    return abs(actual - expected) <= tolerance
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private let key = UsageRhythmSeriesKey(provider: "provider-a", account: "account-a", window: "weekly")

private func regularHistory(now: Date, remainingNow: Double = 50) -> UsageRhythmSeries {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let today = calendar.startOfDay(for: now)
    let firstDay = calendar.date(byAdding: .day, value: -2, to: today)!
    let secondDay = calendar.date(byAdding: .day, value: -1, to: today)!
    let reset = now.addingTimeInterval(12 * 3600)
    var points: [UsageRhythmPoint] = []

    for (dayIndex, day) in [firstDay, secondDay].enumerated() {
        let base = dayIndex == 0 ? 90.0 : 75.0
        for hour in 8...11 {
            for minute in stride(from: 0, through: 30, by: 10) {
                let burn = hour == 9 ? Double(minute) / 2 : (hour > 9 ? 15 : 0)
                let timestamp = day.addingTimeInterval(Double(hour * 60 + minute) * 60)
                points.append(UsageRhythmPoint(sampledAt: timestamp, remainingPercent: base - burn, resetsAt: reset))
            }
        }
    }
    points.append(UsageRhythmPoint(sampledAt: now, remainingPercent: remainingNow, resetsAt: reset))
    return UsageRhythmSeries(key: key, points: points)
}

private func testHourlyProjection() throws {
    let now = utcDate(2026, 3, 3, 8, 30)
    let deadline = utcDate(2026, 3, 3, 10, 30)
    let series = regularHistory(now: now)
    let projection = UsageRhythm.evaluate(series: series, now: now, deadline: deadline, timeZone: TimeZone(secondsFromGMT: 0)!)
    try expect(projection.state == .sufficient, "future local hours with qualified history are sufficient")
    try expect(projection.deadlineStatus == .enough, "projected demand fits the remaining quota")
    try expect(close(projection.hourlyProfiles[8].burnPercentPerHour, 0), "observed zero-burn hour remains a measured quiet hour")
    try expect(close(projection.hourlyProfiles[9].burnPercentPerHour, 15), "busy local hour rate is \(String(describing: projection.hourlyProfiles[9].burnPercentPerHour))")
    try expect(close(projection.hourlyProfiles[10].burnPercentPerHour, 0), "second quiet local hour remains zero")
    try expect(close(projection.expectedBurnPercent, 15), "projection sums local-hour rates only over future time")
    try expect(close(projection.remainingAtDeadlinePercent, 35), "remaining quota is projected through the deadline")
    try expect(close(projection.deficitPercent, 0) && close(projection.coverageRatio, 1), "complete local-hour coverage has no deficit")

    let short = UsageRhythm.evaluate(series: regularHistory(now: now, remainingNow: 10), now: now,
                                     deadline: deadline, timeZone: TimeZone(secondsFromGMT: 0)!)
    try expect(short.deadlineStatus == .short && close(short.deficitPercent, 5), "projected excess demand is a shortfall")
    try expect(close(short.remainingAtDeadlinePercent, 0), "short projection clamps remaining quota to zero")
    try expect(short.estimatedExhaustionAt == utcDate(2026, 3, 3, 9, 40), "hourly projection estimates exhaustion inside the busy hour")
}

private func testCoverageAndIsolation() throws {
    let now = utcDate(2026, 3, 3, 8, 30)
    let timezone = TimeZone(secondsFromGMT: 0)!
    let series = regularHistory(now: now)
    let long = UsageRhythm.evaluate(series: series, now: now, deadline: now.addingTimeInterval(24 * 3600), timeZone: timezone)
    try expect(long.state == .unknown && long.deadlineStatus == .unknown, "sparse local-hour coverage over a long horizon stays unknown")
    try expect((long.coverageRatio ?? 1) < 0.5 && long.expectedBurnPercent == nil, "projection exposes missing future-hour coverage")

    let qualified = UsageRhythm.evaluate(series: series, now: now, deadline: utcDate(2026, 3, 3, 13), timeZone: timezone)
    try expect(qualified.state == .qualified && qualified.deadlineStatus == .enough, "a material but incomplete hourly profile returns a qualified estimate")
    try expect(close(qualified.coverageRatio, 3.5 / 4.5), "coverage reflects direct local-hour observations")

    let otherKey = UsageRhythmSeriesKey(provider: "provider-b", account: "account-a", window: "weekly")
    let other = UsageRhythmSeries(key: otherKey, points: [
        UsageRhythmPoint(sampledAt: now.addingTimeInterval(-60), remainingPercent: 80, resetsAt: now.addingTimeInterval(3600)),
        UsageRhythmPoint(sampledAt: now, remainingPercent: 70, resetsAt: now.addingTimeInterval(3600)),
    ])
    let otherProjection = UsageRhythm.evaluate(series: other, now: now, deadline: now.addingTimeInterval(3600), timeZone: timezone)
    try expect(other.key != series.key && otherProjection.state == .unknown && close(otherProjection.observedHistoryHours, 1.0 / 60),
               "a different provider key evaluates only its own sparse history")

    let noDeadline = UsageRhythm.evaluate(series: series, now: now, deadline: nil, timeZone: timezone)
    try expect(noDeadline.state == .unknown && noDeadline.deadlineStatus == .unknown, "missing reset deadline stays unknown")
    let tooFar = UsageRhythm.evaluate(series: series, now: now, deadline: now.addingTimeInterval(9 * 24 * 3600), timeZone: timezone)
    try expect(tooFar.state == .unknown, "nonsensical distant reset dates are bounded")
    let stale = UsageRhythm.evaluate(series: regularHistory(now: now.addingTimeInterval(-901)), now: now,
                                     deadline: now.addingTimeInterval(3600), timeZone: timezone)
    try expect(stale.state == .unknown, "stale latest observation cannot support a projection")
}

private func testMissingRefillAndCensoredIntervals() throws {
    let now = utcDate(2026, 3, 3, 8, 30)
    let timezone = TimeZone(secondsFromGMT: 0)!
    var utcCalendar = Calendar(identifier: .gregorian)
    utcCalendar.timeZone = timezone
    var points = regularHistory(now: now).points
    let days = points.map(\.sampledAt).sorted()
    let olderDay = utcCalendar.startOfDay(for: days[0])
    let reset = now.addingTimeInterval(12 * 3600)

    // Remove the second day's 09:10, 09:20 and 09:30 observations. The resulting
    // 60-minute hole must not be counted as a quiet hour.
    let dayBefore = utcCalendar.date(byAdding: .day, value: -1, to: utcCalendar.startOfDay(for: now))!
    points.removeAll { point in
        let parts = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: point.sampledAt)
        return point.sampledAt >= dayBefore && point.sampledAt < now && parts.hour == 9 && parts.minute != 0
    }
    let gap = UsageRhythm.evaluate(series: UsageRhythmSeries(key: key, points: points), now: now,
                                   deadline: utcDate(2026, 3, 3, 10, 30), timeZone: timezone)
    try expect(gap.hourlyProfiles[9].burnPercentPerHour == nil && gap.hourlyProfiles[9].observedDays == 1,
               "missing samples do not become a measured zero-burn hour")
    try expect(gap.state == .qualified && close(gap.coverageRatio, 0.5), "material direct coverage permits a qualified fallback")

    // A refill transition and a reset-time transition are excluded from the
    // interval rate. The remaining valid intervals produce 12 points per hour
    // after weighting by the shorter observed duration.
    points = regularHistory(now: now).points
    let changedReset = reset.addingTimeInterval(3600)
    points = points.map { point in
        let parts = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: point.sampledAt)
        guard point.sampledAt >= olderDay,
              point.sampledAt < dayBefore,
              parts.hour == 9 || parts.hour == 10 || parts.hour == 11
        else { return point }
        if parts.hour == 9 {
            let value: Double = switch parts.minute {
            case 0: 90
            case 10: 85
            case 20: 90 // observed refill: 85 -> 90 must not be treated as negative burn
            default: 80 // reset-time change at 09:30: 90 -> 80 must not be counted
            }
            return UsageRhythmPoint(sampledAt: point.sampledAt, remainingPercent: value,
                                    resetsAt: parts.minute == 30 ? changedReset : reset)
        }
        return UsageRhythmPoint(sampledAt: point.sampledAt, remainingPercent: 80, resetsAt: changedReset)
    }
    let transitions = UsageRhythm.evaluate(series: UsageRhythmSeries(key: key, points: points), now: now,
                                           deadline: utcDate(2026, 3, 3, 10, 30), timeZone: timezone)
    try expect(close(transitions.hourlyProfiles[9].burnPercentPerHour, 12), "refill and reset-boundary intervals do not inflate per-hour burn")

    let expiredReset = utcDate(2026, 3, 1, 9, 45)
    points = regularHistory(now: now).points.map { point in
        let parts = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: point.sampledAt)
        guard point.sampledAt >= olderDay,
              point.sampledAt < dayBefore,
              parts.hour == 9 || (parts.hour == 10 && parts.minute == 0)
        else { return point }
        return UsageRhythmPoint(sampledAt: point.sampledAt, remainingPercent: point.remainingPercent, resetsAt: expiredReset)
    }
    let resetCrossing = UsageRhythm.evaluate(series: UsageRhythmSeries(key: key, points: points), now: now,
                                             deadline: utcDate(2026, 3, 3, 10, 30), timeZone: timezone)
    try expect(close(resetCrossing.hourlyProfiles[9].burnPercentPerHour, 20), "intervals spanning a known reset timestamp are excluded")

    // Reaching zero censors later interval usage; its apparently flat readings
    // must not add quiet-hour coverage after exhaustion.
    points = regularHistory(now: now).points.map { point in
        let parts = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: point.sampledAt)
        guard point.sampledAt >= olderDay, point.sampledAt < dayBefore, parts.hour == 10 else { return point }
        return UsageRhythmPoint(sampledAt: point.sampledAt, remainingPercent: 0, resetsAt: reset)
    }
    let censored = UsageRhythm.evaluate(series: UsageRhythmSeries(key: key, points: points), now: now,
                                        deadline: utcDate(2026, 3, 3, 10, 30), timeZone: timezone)
    try expect(censored.hourlyProfiles[10].burnPercentPerHour == nil && censored.hourlyProfiles[10].observedDays == 1,
               "zero remaining censors subsequent intervals instead of treating them as quiet")
}

private func testFallBackDST() throws {
    let timezone = TimeZone(identifier: "America/Los_Angeles")!
    let now = utcDate(2026, 11, 3, 9, 30) // 01:30 PST, after the fall-back transition
    let reset = now.addingTimeInterval(4 * 3600)
    var points: [UsageRhythmPoint] = []

    // Oct 31 local 00:00–03:00 PDT, including one actual hour at local 01:00.
    for minute in stride(from: 0, through: 180, by: 30) {
        points.append(UsageRhythmPoint(sampledAt: utcDate(2026, 10, 31, 7).addingTimeInterval(Double(minute) * 60),
                                       remainingPercent: 90, resetsAt: reset))
    }
    // Nov 1 01:00 PDT through 02:00 PST spans two actual hours, both labeled 01.
    for step in 0...4 {
        points.append(UsageRhythmPoint(sampledAt: utcDate(2026, 11, 1, 8).addingTimeInterval(Double(step * 30 * 60)),
                                       remainingPercent: 90 - Double(step * 5), resetsAt: reset))
    }
    points.append(UsageRhythmPoint(sampledAt: now, remainingPercent: 50, resetsAt: reset))

    let projection = UsageRhythm.evaluate(
        series: UsageRhythmSeries(key: key, points: points),
        now: now,
        deadline: utcDate(2026, 11, 3, 10, 30), // 02:30 PST, one elapsed hour later
        timeZone: timezone)
    try expect(close(projection.hourlyProfiles[1].observedHours, 3), "repeated fall-back local hour combines its actual elapsed coverage")
    try expect(projection.hourlyProfiles[1].observedDays == 2, "DST profile retains distinct local dates")
    try expect(projection.state == .qualified && close(projection.coverageRatio, 0.5), "future DST hours use actual elapsed time and qualified local coverage")
}

private func run() throws {
    try testHourlyProjection()
    try testCoverageAndIsolation()
    try testMissingRefillAndCensoredIntervals()
    try testFallBackDST()
    print("Usage rhythm fixtures passed")
}

@main
private struct UsageRhythmHarness {
    static func main() {
        do { try run() } catch {
            fputs("Usage rhythm fixture failure: \(error)\n", stderr)
            exit(1)
        }
    }
}
