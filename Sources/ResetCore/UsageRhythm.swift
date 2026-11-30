import Foundation

/// The quota identity that scopes a rhythm history. Provider, account, and
/// window must all match before observations can contribute to a projection.
public struct UsageRhythmSeriesKey: Codable, Hashable, Sendable {
    public let provider: String
    public let account: String
    public let window: String

    public init(provider: String, account: String, window: String) {
        self.provider = provider
        self.account = account
        self.window = window
    }
}

/// One provider observation, expressed as remaining quota rather than used quota.
public struct UsageRhythmPoint: Codable, Equatable, Sendable {
    public let sampledAt: Date
    public let remainingPercent: Double
    public let resetsAt: Date?

    public init(sampledAt: Date, remainingPercent: Double, resetsAt: Date?) {
        self.sampledAt = sampledAt
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
    }
}

/// A caller supplies one already-isolated series for one provider/account/window.
public struct UsageRhythmSeries: Codable, Equatable, Sendable {
    public let key: UsageRhythmSeriesKey
    public let points: [UsageRhythmPoint]

    public init(key: UsageRhythmSeriesKey, points: [UsageRhythmPoint]) {
        self.key = key
        self.points = points
    }
}

public struct UsageRhythmProjection: Equatable, Sendable {
    public enum State: String, Sendable {
        case unknown
        /// Some future local hours use the observed all-hours rate as a fallback.
        case qualified
        /// Every projected local hour has enough direct history.
        case sufficient
    }

    public enum DeadlineStatus: String, Sendable {
        case unknown
        /// The projected burn fits within the available quota.
        case enough
        /// The projected demand exceeds the available quota.
        case short
    }

    public struct HourProfile: Equatable, Sendable, Identifiable {
        public let localHour: Int
        /// Percentage points burned per elapsed hour. Nil means the local-hour
        /// bucket did not meet the coverage threshold; a measured zero is 0.
        public let burnPercentPerHour: Double?
        public let observedHours: Double
        public let observedDays: Int

        public var id: Int { localHour }

        public init(localHour: Int, burnPercentPerHour: Double?, observedHours: Double, observedDays: Int) {
            self.localHour = localHour
            self.burnPercentPerHour = burnPercentPerHour
            self.observedHours = observedHours
            self.observedDays = observedDays
        }
    }

    public let state: State
    public let deadlineStatus: DeadlineStatus
    public let currentRemainingPercent: Double?
    /// Estimated demand through the deadline before applying the quota cap.
    public let expectedBurnPercent: Double?
    /// Quota remaining at the deadline, clamped to 0...100.
    public let remainingAtDeadlinePercent: Double?
    /// Demand beyond the available quota, in percentage points.
    public let deficitPercent: Double?
    public let estimatedExhaustionAt: Date?
    public let hoursUntilDeadline: Double?
    /// Share of the future duration backed by qualified local-hour buckets.
    public let coverageRatio: Double?
    public let observedHistoryHours: Double
    /// Elapsed span between the first and last qualifying observed intervals.
    public let observedSpanHours: Double
    public let hourlyProfiles: [HourProfile]

    public init(
        state: State,
        deadlineStatus: DeadlineStatus,
        currentRemainingPercent: Double?,
        expectedBurnPercent: Double?,
        remainingAtDeadlinePercent: Double?,
        deficitPercent: Double?,
        estimatedExhaustionAt: Date?,
        hoursUntilDeadline: Double?,
        coverageRatio: Double?,
        observedHistoryHours: Double,
        observedSpanHours: Double,
        hourlyProfiles: [HourProfile])
    {
        self.state = state
        self.deadlineStatus = deadlineStatus
        self.currentRemainingPercent = currentRemainingPercent
        self.expectedBurnPercent = expectedBurnPercent
        self.remainingAtDeadlinePercent = remainingAtDeadlinePercent
        self.deficitPercent = deficitPercent
        self.estimatedExhaustionAt = estimatedExhaustionAt
        self.hoursUntilDeadline = hoursUntilDeadline
        self.coverageRatio = coverageRatio
        self.observedHistoryHours = observedHistoryHours
        self.observedSpanHours = observedSpanHours
        self.hourlyProfiles = hourlyProfiles
    }
}

/// Projects quota consumption through a deadline using a rolling local-hour
/// profile. Quiet intervals contribute a measured zero; missing intervals do not.
public enum UsageRhythm {
    public static let lookback: TimeInterval = 7 * 24 * 60 * 60
    public static let maximumProjectionHorizon: TimeInterval = 8 * 24 * 60 * 60
    public static let maximumInterval: TimeInterval = 30 * 60
    public static let maximumLatestAge: TimeInterval = 15 * 60
    public static let minimumHistorySpan: TimeInterval = 24 * 60 * 60
    public static let minimumObservedTime: TimeInterval = 4 * 60 * 60
    public static let minimumHourObservedTime: TimeInterval = 30 * 60
    public static let minimumDistinctDays = 2

    private struct Bucket {
        var burnPercent = 0.0
        var observedSeconds = 0.0
        var days = Set<Int>()
    }

    private struct ForecastSegment {
        let start: Date
        let duration: TimeInterval
        let ratePerHour: Double
        let usesHourProfile: Bool
    }

    public static func evaluate(
        series: UsageRhythmSeries,
        now: Date = .now,
        deadline: Date?,
        timeZone: TimeZone = .current) -> UsageRhythmProjection
    {
        let cutoff = now.addingTimeInterval(-lookback)
        let sortedPoints = uniquePoints(series.points)
            .filter { $0.sampledAt <= now && $0.sampledAt >= cutoff.addingTimeInterval(-maximumInterval) }
            .filter { $0.remainingPercent.isFinite && (0...100).contains($0.remainingPercent) }

        let latestPoint = sortedPoints.last
        let currentRemaining = latestPoint?.remainingPercent
        var buckets = Array(repeating: Bucket(), count: 24)
        var observedSeconds = 0.0
        var firstObservedAt: Date?
        var lastObservedAt: Date?
        var observedDays = Set<Int>()
        var totalBurnPercent = 0.0

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        if sortedPoints.count >= 2 {
            for index in 1..<sortedPoints.count {
                let previous = sortedPoints[index - 1]
                let current = sortedPoints[index]
                let interval = current.sampledAt.timeIntervalSince(previous.sampledAt)
                guard interval > 0,
                      interval <= maximumInterval,
                      sameQuotaResetTime(previous.resetsAt, current.resetsAt),
                      previous.remainingPercent > 0,
                      current.remainingPercent <= previous.remainingPercent
                else { continue }
                if let reset = previous.resetsAt, reset <= current.sampledAt { continue }

                let intervalStart = max(previous.sampledAt, cutoff)
                let intervalEnd = current.sampledAt
                let observedDuration = intervalEnd.timeIntervalSince(intervalStart)
                guard observedDuration > 0 else { continue }

                let burn = previous.remainingPercent - current.remainingPercent
                let clippedBurn = burn * observedDuration / interval
                totalBurnPercent += clippedBurn
                observedSeconds += observedDuration
                firstObservedAt = min(firstObservedAt ?? intervalStart, intervalStart)
                lastObservedAt = max(lastObservedAt ?? intervalEnd, intervalEnd)

                var cursor = intervalStart
                while cursor < intervalEnd {
                    guard let localHour = calendar.dateInterval(of: .hour, for: cursor) else { break }
                    let segmentEnd = min(intervalEnd, localHour.end)
                    let segmentDuration = segmentEnd.timeIntervalSince(cursor)
                    guard segmentDuration > 0 else { break }

                    let hour = calendar.component(.hour, from: cursor)
                    let components = calendar.dateComponents([.year, .month, .day], from: cursor)
                    let dayKey = (components.year ?? 0) * 10_000 + (components.month ?? 0) * 100 + (components.day ?? 0)
                    let share = segmentDuration / interval
                    buckets[hour].burnPercent += burn * share
                    buckets[hour].observedSeconds += segmentDuration
                    buckets[hour].days.insert(dayKey)
                    observedDays.insert(dayKey)
                    cursor = segmentEnd
                }
            }
        }

        let profiles = (0..<24).map { hour in
            let bucket = buckets[hour]
            let rate: Double?
            if bucket.observedSeconds >= minimumHourObservedTime,
               bucket.days.count >= minimumDistinctDays
            {
                rate = bucket.burnPercent / (bucket.observedSeconds / 3600)
            } else {
                rate = nil
            }
            return UsageRhythmProjection.HourProfile(
                localHour: hour,
                burnPercentPerHour: rate,
                observedHours: bucket.observedSeconds / 3600,
                observedDays: bucket.days.count)
        }

        let historySpan = (firstObservedAt.flatMap { start in lastObservedAt.map { $0.timeIntervalSince(start) } } ?? 0) / 3600
        let observedHours = observedSeconds / 3600
        let latestAge = latestPoint.map { now.timeIntervalSince($0.sampledAt) }
        let historyIsUsable = observedSeconds >= minimumObservedTime
            && historySpan * 3600 >= minimumHistorySpan
            && observedDays.count >= minimumDistinctDays
        let livePointIsFresh = latestAge.map { $0 >= 0 && $0 <= maximumLatestAge } ?? false

        func result(
            state: UsageRhythmProjection.State,
            deadlineStatus: UsageRhythmProjection.DeadlineStatus = .unknown,
            expectedBurn: Double? = nil,
            remaining: Double? = nil,
            deficit: Double? = nil,
            exhaustion: Date? = nil,
            hoursUntilDeadline: Double? = nil,
            coverageRatio: Double? = nil) -> UsageRhythmProjection
        {
            UsageRhythmProjection(
                state: state,
                deadlineStatus: deadlineStatus,
                currentRemainingPercent: currentRemaining,
                expectedBurnPercent: expectedBurn,
                remainingAtDeadlinePercent: remaining,
                deficitPercent: deficit,
                estimatedExhaustionAt: exhaustion,
                hoursUntilDeadline: hoursUntilDeadline,
                coverageRatio: coverageRatio,
                observedHistoryHours: observedHours,
                observedSpanHours: historySpan,
                hourlyProfiles: profiles)
        }

        guard historyIsUsable, livePointIsFresh,
              let currentRemaining,
              let deadline,
              deadline > now,
              deadline.timeIntervalSince(now) <= maximumProjectionHorizon,
              observedSeconds > 0
        else {
            return result(state: .unknown, hoursUntilDeadline: deadline.map { $0.timeIntervalSince(now) / 3600 })
        }

        let overallRate = totalBurnPercent / observedHours
        var segments: [ForecastSegment] = []
        var cursor = now
        var directlyCoveredSeconds = 0.0
        while cursor < deadline {
            guard let localHour = calendar.dateInterval(of: .hour, for: cursor) else {
                return result(state: .unknown, hoursUntilDeadline: deadline.timeIntervalSince(now) / 3600)
            }
            let segmentEnd = min(deadline, localHour.end)
            let duration = segmentEnd.timeIntervalSince(cursor)
            guard duration > 0 else {
                return result(state: .unknown, hoursUntilDeadline: deadline.timeIntervalSince(now) / 3600)
            }
            let hour = calendar.component(.hour, from: cursor)
            if let hourlyRate = profiles[hour].burnPercentPerHour {
                segments.append(ForecastSegment(start: cursor, duration: duration, ratePerHour: hourlyRate, usesHourProfile: true))
                directlyCoveredSeconds += duration
            } else {
                segments.append(ForecastSegment(start: cursor, duration: duration, ratePerHour: overallRate, usesHourProfile: false))
            }
            cursor = segmentEnd
        }

        let projectedBurn = segments.reduce(0.0) { $0 + $1.ratePerHour * $1.duration / 3600 }
        let usedDirectHourlyCoverage = directlyCoveredSeconds / deadline.timeIntervalSince(now)
        guard usedDirectHourlyCoverage >= 0.5 else {
            return result(
                state: .unknown,
                hoursUntilDeadline: deadline.timeIntervalSince(now) / 3600,
                coverageRatio: min(1, max(0, usedDirectHourlyCoverage)))
        }

        var remainingToSpend = currentRemaining
        var exhaustion: Date?
        for segment in segments where remainingToSpend > 0 {
            let segmentBurn = segment.ratePerHour * segment.duration / 3600
            if segmentBurn >= remainingToSpend, segment.ratePerHour > 0 {
                exhaustion = segment.start.addingTimeInterval(remainingToSpend / segment.ratePerHour * 3600)
                break
            }
            remainingToSpend -= segmentBurn
        }
        if currentRemaining == 0 { exhaustion = now }

        let projectedRemaining = max(0, currentRemaining - projectedBurn)
        let deficit = max(0, projectedBurn - currentRemaining)
        let state: UsageRhythmProjection.State = usedDirectHourlyCoverage >= 1 ? .sufficient : .qualified
        let status: UsageRhythmProjection.DeadlineStatus = projectedBurn > currentRemaining || currentRemaining == 0 ? .short : .enough

        return result(
            state: state,
            deadlineStatus: status,
            expectedBurn: projectedBurn,
            remaining: projectedRemaining,
            deficit: deficit,
            exhaustion: exhaustion,
            hoursUntilDeadline: deadline.timeIntervalSince(now) / 3600,
            coverageRatio: min(1, max(0, usedDirectHourlyCoverage)))
    }

    private static func uniquePoints(_ points: [UsageRhythmPoint]) -> [UsageRhythmPoint] {
        let indexed = points.enumerated().filter { $0.element.sampledAt.timeIntervalSince1970.isFinite }
        let latestAtTimestamp = Dictionary(grouping: indexed, by: { $0.element.sampledAt })
            .values
            .compactMap { group in group.max(by: { $0.offset < $1.offset })?.element }
        return latestAtTimestamp.sorted { $0.sampledAt < $1.sampledAt }
    }
}
