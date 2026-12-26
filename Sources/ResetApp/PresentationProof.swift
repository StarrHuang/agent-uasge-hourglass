import SwiftUI
import ResetCore

/// Repeatable, explicit CLI fixtures. Monitoring is disabled before any view task can run.
@MainActor
enum PresentationProof {
    static func model(state: String) throws -> AppModel {
        guard ["normal", "gemini", "balanced", "fast", "temporary", "untimed", "banked", "stale", "waiting",
               "fallback", "fallback-unknown", "fallback-low", "fallback-short", "fallback-stale"].contains(state) else {
            throw NSError(domain: "PresentationProof", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown presentation proof state: " + state])
        }
        let model = AppModel(monitoringEnabled: false)
        let now = Date()
        model.now = now
        guard state != "waiting" else { return model }
        let account = "preview-account"
        let providerOnly = state.hasPrefix("fallback")
        let rate = state == "fast" ? 4.2 : state == "temporary" ? 6.1 : state == "balanced" ? 1.05 : 0.9
        let reset = now.addingTimeInterval(60 * 3600)
        let window = QuotaWindow(id: "codex:primary", bucketID: "codex", label: "Codex", usedPercent: 37,
                                 durationMinutes: 10080, resetsAt: reset)
        let age = state == "stale" ? 720.0 : 0.0
        if !providerOnly {
            model.snapshot = QuotaSnapshot(sampledAt: now.addingTimeInterval(-age), accountKey: account,
                                           plan: "Pro", windows: [window,
                                               QuotaWindow(id: "codex:5h", bucketID: "codex", label: "Codex · 5h",
                                                           usedPercent: 62, durationMinutes: 300,
                                                           resetsAt: now.addingTimeInterval(4 * 3600))])
        }
        model.history = providerOnly ? [] : (0...336).map { index in
            let hours = -168 + Double(index) / 2
            let usedAtSixHours = max(0, 37 - 6 * rate)
            let used = hours >= -6
                ? 37 + hours * rate
                : 15 + (usedAtSixHours - 15) * ((hours + 168) / 162)
            return QuotaSnapshot(sampledAt: now.addingTimeInterval(hours * 3600 - age), accountKey: account, plan: "Pro",
                windows: [QuotaWindow(id: window.id, bucketID: window.bucketID, label: window.label,
                                      usedPercent: min(100, max(0, used)), durationMinutes: 10080, resetsAt: reset)])
        }
        model.selectedWindowID = providerOnly ? nil : window.id
        if !providerOnly {
            model.bankedResets = BankedResetSnapshot(sampledAt: now.addingTimeInterval(-age), accountKey: account,
                cards: [BankedResetCard(id: "preview-card", grantedAt: now.addingTimeInterval(-86400),
                    expiresAt: now.addingTimeInterval((state == "banked" ? 8 : 84) * 3600))])
        }
        let formatter = ISO8601DateFormatter()
        var forecast: [String: Any] = ["updated_at": formatter.string(from: now), "probabilities": [:], "confidence": "low"]
        if state == "temporary" {
            forecast["official_signal"] = ["at": formatter.string(from: now.addingTimeInterval(-600)),
                "summary": "A reset is scheduled within the next four hours.", "url": "https://x.com/thsottiaux/status/preview",
                "window": ["label": "in four hours", "end_at": formatter.string(from: now.addingTimeInterval(4 * 3600))]]
        }
        if state == "untimed" {
            forecast["official_signal"] = ["at": formatter.string(from: now.addingTimeInterval(-600)),
                "signal_type": "promise", "tweet_id": "preview-promise", "summary": "An additional reset has been announced; timing is not yet confirmed.",
                "url": "https://x.com/thsottiaux/status/preview"]
        }
        model.radar = RadarData(forecast: try JSONDecoder().decode(RadarForecast.self, from: JSONSerialization.data(withJSONObject: forecast)),
            timeline: try JSONDecoder().decode(RadarTimeline.self, from: Data(#"{"updated_at":"preview","events":[]}"#.utf8)), fetchedAt: now)
        let hour = Calendar.current.dateInterval(of: .hour, for: now)!.start
        let rows = (0..<24).flatMap { index in
            ["gpt-6-luna", "gpt-6.1-sol"].enumerated().map { modelIndex, name in
                let input = Int64((index * 7919 + modelIndex * 17431) % 240_000 + 12_721)
                let output = input / 7
                return HourlyModelTokens(hour: hour.addingTimeInterval(Double(-index) * 3600), model: name,
                    inputTokens: input, cachedInputTokens: input / 3, outputTokens: output,
                    reasoningOutputTokens: output / 4, totalTokens: input + output, eventCount: index % 5 + 1)
            }
        }
        model.tokenReport = LocalTokenReport(generatedAt: now, rows: rows, filesRead: 12, latestEventAt: now)

        func makeSeries(provider: String, account: String, window: String, label: String,
                        startingRemaining: Double, currentRemaining: Double, resetAt: Date) -> ProviderHistorySeries {
            let key = UsageRhythmSeriesKey(provider: provider, account: account, window: window)
            let points = (0...336).map { index in
                let fraction = Double(index) / 336
                let remaining = startingRemaining + (currentRemaining - startingRemaining) * fraction
                return UsageRhythmPoint(sampledAt: now.addingTimeInterval(-168 * 3600 + Double(index) * 1800),
                                        remainingPercent: remaining, resetsAt: resetAt)
            }
            return ProviderHistorySeries(key: key, label: label, points: points)
        }
        func makeRow(_ series: ProviderHistorySeries) -> SubscriptionRow {
            let point = series.points.last!
            let projection = UsageRhythm.evaluate(
                series: UsageRhythmSeries(key: series.key, points: series.points), now: now,
                deadline: point.resetsAt, timeZone: .current)
            return SubscriptionRow(provider: series.key.provider, key: series.key, label: series.label,
                                   point: point, forecast: projection)
        }
        let codexWeekly = makeSeries(provider: "Codex", account: account, window: window.id, label: L("每周额度"),
                                     startingRemaining: 78, currentRemaining: 63, resetAt: reset)
        let codexFiveHour = makeSeries(provider: "Codex", account: account, window: "codex:5h", label: L("5 小时额度"),
                                       startingRemaining: 76, currentRemaining: 38,
                                       resetAt: now.addingTimeInterval(4 * 3600))
        let claudeWeeklyReset = now.addingTimeInterval(50 * 3600)
        let claudeFiveHourReset = now.addingTimeInterval(2 * 3600)
        let claudeWeekly = makeSeries(provider: "Claude", account: "claude-profile:preview", window: "claude-7d",
                                      label: L("每周额度"), startingRemaining: 82, currentRemaining: 64,
                                      resetAt: claudeWeeklyReset)
        let claudeFiveHour = makeSeries(provider: "Claude", account: "claude-profile:preview", window: "claude-5h",
                                        label: L("5 小时额度"), startingRemaining: 88, currentRemaining: 72,
                                        resetAt: claudeFiveHourReset)
        let gemini = state == "gemini"
        let weeklyRemaining = gemini ? 87.0 : 46.0
        let shortRemaining = gemini ? 95.0 : 18.0
        let shortID = gemini ? "gemini-5h" : "claude-gpt-5h"
        let shortGroup = gemini ? "Gemini" : "Claude/GPT"
        let antigravityWeeklyReset = now.addingTimeInterval((gemini ? 40 : 56) * 3600)
        let antigravityFiveHourReset = now.addingTimeInterval(2.5 * 3600)
        let antigravityWeekly = makeSeries(provider: "Antigravity", account: "antigravity:preview", window: "gemini-weekly",
                                           label: "Gemini · \(L("每周额度"))", startingRemaining: gemini ? 97 : 68, currentRemaining: weeklyRemaining,
                                           resetAt: antigravityWeeklyReset)
        let antigravityFiveHour = makeSeries(provider: "Antigravity", account: "antigravity:preview", window: shortID,
                                             label: shortGroup + " · " + L("5 小时额度"), startingRemaining: gemini ? 100 : 66,
                                             currentRemaining: shortRemaining, resetAt: antigravityFiveHourReset)
        let providerSeries = providerOnly
            ? [claudeWeekly, claudeFiveHour, antigravityWeekly, antigravityFiveHour]
            : [codexWeekly, codexFiveHour, claudeWeekly, claudeFiveHour, antigravityWeekly, antigravityFiveHour]
        var providerRows = providerSeries.map(makeRow)
        let claudeSnapshot = AntigravityQuotaSnapshot(sampledAt: now, quotas: [
            AntigravityQuota(id: "claude-5h", group: "Claude Code Subscription", label: "Five Hour Limit",
                             window: "5h", remainingPercent: 72, resetsAt: claudeFiveHourReset),
            AntigravityQuota(id: "claude-7d", group: "Claude Code Subscription", label: "Seven Day Limit",
                             window: "7d", remainingPercent: 64, resetsAt: claudeWeeklyReset)
        ])
        let antigravitySnapshot = AntigravityQuotaSnapshot(sampledAt: now, quotas: [
            AntigravityQuota(id: "gemini-weekly", group: "Gemini", label: "Weekly Quota",
                             window: "weekly", remainingPercent: weeklyRemaining, resetsAt: antigravityWeeklyReset),
            AntigravityQuota(id: shortID, group: shortGroup, label: "Five Hour Quota",
                             window: "5h", remainingPercent: shortRemaining, resetsAt: antigravityFiveHourReset)
        ])
        if state == "fallback-unknown" || state == "fallback-low" || state == "fallback-short" || state == "fallback-stale" {
            let remaining = state == "fallback-low" || state == "fallback-stale" ? 18.0 : 45.0
            let forecastStatus: UsageRhythmProjection.DeadlineStatus = state == "fallback-short" ? .short : .unknown
            let sampleTime = state == "fallback-stale" ? now.addingTimeInterval(-601) : now
            let key = UsageRhythmSeriesKey(provider: "Claude", account: "claude-profile:preview", window: "claude-5h")
            let resetAt = now.addingTimeInterval(2 * 3600)
            let point = UsageRhythmPoint(sampledAt: sampleTime, remainingPercent: remaining, resetsAt: resetAt)
            let projection = UsageRhythmProjection(
                state: forecastStatus == .short ? .sufficient : .unknown,
                deadlineStatus: forecastStatus, currentRemainingPercent: remaining,
                expectedBurnPercent: forecastStatus == .short ? 12 : nil,
                remainingAtDeadlinePercent: forecastStatus == .short ? 0 : nil,
                deficitPercent: forecastStatus == .short ? 12 : nil,
                estimatedExhaustionAt: forecastStatus == .short ? now.addingTimeInterval(3600) : nil,
                hoursUntilDeadline: 2, coverageRatio: forecastStatus == .short ? 1 : nil,
                observedHistoryHours: forecastStatus == .short ? 12 : 0,
                observedSpanHours: forecastStatus == .short ? 48 : 0, hourlyProfiles: [])
            providerRows = [SubscriptionRow(provider: "Claude", key: key, label: L("5 小时额度"),
                                            point: point, forecast: projection)]
            let series = ProviderHistorySeries(key: key, label: L("5 小时额度"), points: [point])
            model.setPresentationProviders(claude: claudeSnapshot, antigravity: antigravitySnapshot,
                                          rows: providerRows, series: [series])
        } else {
            model.setPresentationProviders(claude: claudeSnapshot, antigravity: antigravitySnapshot,
                                          rows: providerRows, series: providerSeries, usesCLI: gemini)
        }
        return model
    }
}
