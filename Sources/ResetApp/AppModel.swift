import Foundation
import Combine
import ResetCore
import AppKit

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot: QuotaSnapshot?
    @Published var history: [QuotaSnapshot] = []
    @Published var selectedWindowID: String?
    @Published var refreshing = false
    @Published var error: String?
    @Published var bankedResets: BankedResetSnapshot?
    @Published var bankedError: String?
    @Published var radar: RadarData?
    @Published var radarError: String?
    @Published var now = Date()
    @Published var page = "dashboard"
    @Published var horizonHours: Double = 24
    @Published var scenarioMultiplier = 1.0
    @Published var exportMessage: String?
    @Published var tokenReport: LocalTokenReport?
    @Published var tokensLoading = false
    @Published var tokenError: String?
    @Published private(set) var antigravity: AntigravityQuotaSnapshot?
    @Published private(set) var antigravityError: String?
    @Published private(set) var antigravityLoading = false
    @Published private(set) var claude: AntigravityQuotaSnapshot?
    @Published private(set) var claudeError: String?
    @Published private(set) var subscriptionReport: SubscriptionReport?
    @Published private(set) var subscriptionHistoryError: String?
    private var claudeScope: String?
    private var antigravityScope: String?
    private let subscriptionHistory = SubscriptionHistory()
    let evening = EveningNotification()
    private var antigravitySession: String?
    private var antigravityLedger = AntigravityAlertLedger()
    private let tokenReader = LocalTokenUsageReader()
    let reminders = ResetNotificationController()
    private var monitor: Task<Void, Never>?
    private let monitoringEnabled: Bool
    init(monitoringEnabled: Bool = true) { self.monitoringEnabled = monitoringEnabled }
    func startMonitoring() {
        guard monitoringEnabled, monitor == nil else { return }
        monitor = Task {
            await reminders.start(requestEveningPermission: evening.enabled)
            await refresh()
            var lastRefresh = Date()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                now = Date()
                await checkReminders()
                if Date().timeIntervalSince(lastRefresh) >= 300 {
                    await refresh()
                    lastRefresh = Date()
                }
            }
        }
    }
    var liveRemainingPercent: Double? {
        guard let snapshot, let window = mainWindow, snapshot.sampledAt <= now,
              now.timeIntervalSince(snapshot.sampledAt) <= 600 else { return nil }
        return 100 - window.usedPercent
    }
    var usableBankedCount: Int {
        guard bankedError == nil, let bankedResets, bankedResets.accountKey == snapshot?.accountKey,
              bankedResets.sampledAt <= now, now.timeIntervalSince(bankedResets.sampledAt) <= 600 else { return 0 }
        return bankedResets.cards.filter { $0.expiresAt > now }.count
    }
    var extraResetAdvice: ExtraResetAdvice { ExtraResetAdvice.evaluate(radar, now: now) }
    var temporaryResetPace: DeadlinePace? {
        guard let window = mainWindow, let snapshot else { return nil }
        let advice = extraResetAdvice
        let deadline = [.upcoming, .observation, .elapsed].contains(advice.state) ? advice.deadline : nil
        return DeadlinePace.evaluate(window: window, observedAt: snapshot.sampledAt, history: history,
                                     accountKey: snapshot.accountKey, deadline: deadline, now: now)
    }
    var hasTemporaryTarget: Bool { [.upcoming, .observation, .announced].contains(extraResetAdvice.state) }
    var normalDeadlinePace: DeadlinePace? {
        guard let window = mainWindow, let snapshot else { return nil }
        return DeadlinePace.evaluate(window: window, observedAt: snapshot.sampledAt, history: history,
            accountKey: snapshot.accountKey, deadline: window.resetsAt, now: now)
    }
    private enum MenuDeadlineSource {
        case bankedCard
        case temporaryReset
        case weeklyReset

        var explanation: String {
            switch self {
            case .bankedCard: L("储备卡到期（需手动兑换，不会自动回补）")
            case .temporaryReset: L("临时重置目标")
            case .weeklyReset: L("正常订阅重置")
            }
        }
    }
    private var menuDeadlineCandidate: (date: Date, source: MenuDeadlineSource)? {
        var candidates: [(date: Date, source: MenuDeadlineSource)] = []
        if let snapshot, snapshot.sampledAt <= now, now.timeIntervalSince(snapshot.sampledAt) <= 600,
           let reset = mainWindow?.resetsAt, reset > now {
            candidates.append((reset, .weeklyReset))
        }
        let advice = extraResetAdvice
        if advice.state == .upcoming, let deadline = advice.deadline, deadline > now {
            candidates.append((deadline, .temporaryReset))
        }
        if bankedError == nil, let bankedResets, bankedResets.accountKey == snapshot?.accountKey,
           bankedResets.sampledAt <= now, now.timeIntervalSince(bankedResets.sampledAt) <= 600 {
            candidates += bankedResets.cards.filter { $0.expiresAt > now }
                .map { ($0.expiresAt, .bankedCard) }
        }
        return candidates.min { $0.date < $1.date }
    }
    var menuDeadline: Date? { menuDeadlineCandidate?.date }
    var menuDeadlineExplanation: String? {
        guard let candidate = menuDeadlineCandidate else { return nil }
        if case .temporaryReset = candidate.source { return extraResetAdvice.targetName }
        return candidate.source.explanation
    }
    var menuDeadlineHours: String? {
        guard let deadline = menuDeadline else { return nil }
        let hours = deadline.timeIntervalSince(now) / 3600
        if hours > 48 { return String(format: L("%.1f天"), hours / 24) }
        return hours < 0.05 ? "<0.1h" : String(format: "%.1fh", hours)
    }
    private var menuDeadlineSuffix: String { menuDeadlineHours.map { " " + $0 } ?? "" }
    var menuPace: DeadlinePace? {
        guard let window = mainWindow, let snapshot else { return nil }
        return DeadlinePace.evaluate(window: window, observedAt: snapshot.sampledAt, history: history,
            accountKey: snapshot.accountKey, deadline: menuDeadline, now: now)
    }
    var menuRunwayLight: DeadlinePace.RunwayLight { menuPace?.runwayLight ?? .unknown }
    var menuBarTitle: String {
        let current = liveRemainingPercent.map { number($0) + "%" } ?? "—%"
        return current + menuDeadlineSuffix
    }
    var menuBarHelp: String {
        guard let window = mainWindow, let snapshot else { return L("尚无账户额度读数；点击打开额度面板。") }
        let fresh = snapshot.sampledAt <= now && now.timeIntervalSince(snapshot.sampledAt) <= 600
        var lines = [L("当前本轮剩余：") + number(100 - window.usedPercent) + "%" + (fresh ? "" : L("（上次读数已过期；状态栏暂不显示当前额度）"))]
        lines.append(menuRunwayLight.explanation)
        if let target = menuDeadline {
            lines.append(L("预测目标：") + (menuDeadlineExplanation ?? "") + " · " + L(ResetTimeDisplay.shanghai(target)) + L(" 北京时间"))
            lines.append(L("距目标：") + L(ResetTimeDisplay.remaining(until: target, now: now)))
        }
        if let pace = menuPace, [.tooSlow, .onTrack, .tooFast].contains(pace.state),
           let remaining = pace.projectedRemainingAtDeadline {
            lines.append(String(format: L("按现速到目标时，本轮预计剩余：%.1f%%"), remaining))
            if let rate = pace.recentRatePerHour, let required = pace.requiredRatePerHour {
                lines.append(String(format: L("实测 %.2f → 目标 %.2f 百分点/小时"), rate, required))
            }
            if let multiplier = pace.speedMultiplier {
                lines.append(String(format: L("建议调整到当前速度的 %.2f 倍，以本轮恰好用尽为目标。"), multiplier))
            } else { lines.append(L("近期实测为零：需启动任务，不能计算有限的加速倍数。")) }
        } else { lines.append(L("— 表示缺少有效速度样本、读数过期或目标已到；不估算倍速。")) }
        if hasTemporaryTarget { lines.append(L("有临时重置公告；到账时间以账户实际回补为准。")) }
        if usableBankedCount > 0 { lines.append(L("另有 {{0}} 张储备卡，需手动兑换；不计入本轮预计余量。下拉查看到期与衔接安排。", String(describing: usableBankedCount))) }
        return lines.joined(separator: "\n")
    }
    var mainWindow: QuotaWindow? {
        snapshot?.windows.first(where: { $0.bucketID == "codex" && $0.durationMinutes == 10080 })
            ?? snapshot?.windows.first(where: { $0.bucketID == "codex" })
    }
    var secondaryWindows: [QuotaWindow] { snapshot?.windows.filter { $0.id != mainWindow?.id } ?? [] }
    var selectedWindow: QuotaWindow? {
        snapshot?.windows.first(where: { $0.id == selectedWindowID }) ?? mainWindow ?? snapshot?.windows.first
    }
    var weeklyPace: WeeklyPace? {
        guard let mainWindow, let snapshot else { return nil }
        return WeeklyPace.evaluate(window: mainWindow, observedAt: snapshot.sampledAt, now: now)
    }
    var forecast: WindowForecast? {
        guard let selectedWindow, let snapshot else { return nil }
        return ForecastEngine.forecast(window: selectedWindow, history: history, accountKey: snapshot.accountKey, now: now)
    }
    var recentPoints: [(Date, Double)] {
        guard let selectedWindow, let snapshot else { return [] }
        return ForecastEngine.cycleSamples(window: selectedWindow, history: history, accountKey: snapshot.accountKey)
            .map { ($0.sampledAt, $0.windows.first(where: { $0.id == selectedWindow.id })!.usedPercent) }
    }
    var effectiveRate: Double? { forecast?.recentRatePerHour ?? forecast?.baselineRatePerHour }
    var usesBaseline: Bool { forecast?.recentRatePerHour == nil && forecast?.baselineRatePerHour != nil }
    var usablePrediction: Bool {
        guard let forecast else { return false }
        return forecast.state == .ready || forecast.state == .insufficientHistory
    }
    var projectedRemaining: Double? {
        guard usablePrediction, let window = selectedWindow, let reset = window.resetsAt,
              let rate = effectiveRate else { return nil }
        return max(0, 100 - window.usedPercent - rate * max(0, reset.timeIntervalSince(now) / 3600))
    }
    var predictionTitle: String {
        switch weeklyPace?.state {
        case .ahead: return L("蹬太快啦，额度可能撑不到重置")
        case .surplus: return L("额度很宽裕，可以使劲蹬")
        case .balanced: return L("节奏刚刚好，稳稳蹬到重置")
        case .exhausted: return L("额度已用完，等账户重置")
        case .stale: return L("读数过期啦，先看看仪表盘")
        case .waitingForReset: return L("到重置时间啦，等服务端确认")
        default: return L("等待有效的节奏读数")
        }
    }
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false; now = Date() }
        async let tokenRefresh: Void = refreshTokens()
        async let radarRefresh: Void = refreshRadarIfNeeded()
        async let claudeRefresh: Void = refreshClaude()
        async let antigravityRefresh: Void = refreshAntigravity()
        var failureStage = L("额度读取失败")
        do {
            let live = try await Task.detached { try CodexAppServerClient().fetchSnapshot() }.value
            // Publish only a successfully fetched account. Old account history never mixes in.
            if snapshot?.accountKey != live.accountKey { bankedResets = nil; bankedError = nil }
            snapshot = live
            if !live.windows.contains(where: { $0.id == selectedWindowID }) {
                selectedWindowID = live.windows.first(where: { $0.bucketID == "codex" && $0.durationMinutes == 10080 })?.id
                    ?? live.windows.first(where: { $0.bucketID == "codex" })?.id
                    ?? live.windows.first?.id
            }
            failureStage = L("额度已读取，但历史保存失败")
            // JSON 读写在后台执行；复用成功落盘的结果，避免再次读取整个文件。
            history = try await Task.detached {
                try QuotaHistoryStore().append(live).filter { $0.accountKey == live.accountKey }
            }.value
            error = nil
            do { bankedResets = try await BankedResetReader().read(accountKey: live.accountKey); bankedError = nil }
            catch { bankedError = L("储备重置卡读取失败：{{0}}", String(describing: error.localizedDescription)) }
        } catch {
            self.error = "\(failureStage)：\(error.localizedDescription)"
        }
        await radarRefresh
        await tokenRefresh
        await antigravityRefresh
        await claudeRefresh
        await updateSubscriptionReport()
        await checkReminders()
    }
    func checkReminders() async {
        guard monitor != nil else { return }
        let currentTime = Date()
        let normalPace: DeadlinePace?
        if let window = mainWindow, let snapshot {
            normalPace = DeadlinePace.evaluate(window: window, observedAt: snapshot.sampledAt,
                history: history, accountKey: snapshot.accountKey, deadline: window.resetsAt, now: currentTime)
        } else { normalPace = nil }
        let reminder = ResetReminder.evaluate(advice: ExtraResetAdvice.evaluate(radar, now: currentTime),
            window: mainWindow, observedAt: snapshot?.sampledAt, accountKey: snapshot?.accountKey,
            temporaryPace: temporaryResetPace, normalPace: normalPace, now: currentTime,
            bankedResets: bankedError == nil ? bankedResets : nil)
            ?? ResetReminder.banked(bankedError == nil ? bankedResets : nil, accountKey: snapshot?.accountKey, now: currentTime)
        await reminders.reconcile(reminder, now: currentTime, runwayLight: menuRunwayLight)
    }
    func refreshTokens() async {
        guard !tokensLoading else { return }
        tokensLoading = true
        defer { tokensLoading = false }
        do {
            tokenReport = try await tokenReader.read(now: Date())
            tokenError = nil
        } catch {
            tokenError = L("本机 token 统计读取失败：{{0}}", String(describing: error.localizedDescription))
        }
    }

    /// 额度采样独立于 Codex 登录与刷新结果。
    func refreshAntigravity() async {
        guard !antigravityLoading else { return }
        antigravityLoading = true
        defer { antigravityLoading = false }
        do {
            let reading = try await AntigravityClient.fetch()
            if antigravitySession != reading.session || antigravityScope != reading.accountScope {
                antigravityLedger = AntigravityAlertLedger()
                antigravitySession = reading.session
                reminders.clearAntigravityAlert()
            }
            antigravityScope = reading.accountScope
            antigravity = reading.snapshot
            antigravityError = nil
            if !reading.snapshot.quotas.contains(where: { ($0.alertLevel ?? 0) > 0 }) {
                reminders.clearAntigravityAlert()
            }
            var nextLedger = antigravityLedger
            let alerts = nextLedger.update(reading.snapshot, now: Date())
            let submitted = alerts.isEmpty ? true : await reminders.sendAntigravityAlert(alerts)
            if submitted {
                antigravityLedger = nextLedger
            }
        } catch AntigravityClient.Failure.notRunning {
            antigravity = nil
            antigravityError = "请打开 Antigravity 桌面应用并登录。"
            reminders.clearAntigravityAlert()
        } catch is CancellationError {
            return
        } catch {
            antigravity = nil
            antigravityError = "无法读取 Antigravity 额度，请确认应用已登录后重试。"
            reminders.clearAntigravityAlert()
        }
    }
    /// 单独读取 Claude Code 实际公布的订阅窗口；失败只影响这一个服务。
    private func refreshClaude() async {
        do {
            let reading = try await ClaudeSubscriptionClient().fetch()
            claude = reading.snapshot
            claudeScope = reading.accountKey
            claudeError = nil
        } catch {
            claude = nil
            claudeScope = nil
            claudeError = SubscriptionReport.claudeMessage(error)
        }
    }

    /// Codex 优先使用已积累的账户历史，其他订阅使用独立的本机采样。
    private func updateSubscriptionReport() async {
        let clock = Date(), zone = TimeZone.current
        var input: [(key: UsageRhythmSeriesKey, label: String, point: UsageRhythmPoint)] = []
        var codexSeries = [UsageRhythmSeriesKey: [UsageRhythmPoint]]()
        func fresh(_ time: Date) -> Bool { (0...600).contains(clock.timeIntervalSince(time)) }
        if let snapshot, fresh(snapshot.sampledAt), error == nil {
            let cutoff = clock.addingTimeInterval(-8 * 86400)
            let recent = history.filter { $0.sampledAt >= cutoff && $0.accountKey == snapshot.accountKey }
            for w in snapshot.windows where w.bucketID == "codex" {
                let key = UsageRhythmSeriesKey(provider: "Codex", account: snapshot.accountKey, window: w.id)
                let point = UsageRhythmPoint(sampledAt: snapshot.sampledAt, remainingPercent: 100 - w.usedPercent, resetsAt: w.resetsAt)
                let label = w.durationMinutes == 10080 ? L("每周额度") : w.durationMinutes == 300 ? L("5 小时额度") : w.label
                input.append((key, label, point))
                codexSeries[key] = recent.compactMap { sample in
                    guard let window = sample.windows.first(where: { $0.id == w.id }) else { return nil }
                    return UsageRhythmPoint(sampledAt: sample.sampledAt, remainingPercent: 100 - window.usedPercent, resetsAt: window.resetsAt)
                }
                // 持久化的 Codex 历史时间精度是秒，预测使用最新的真实采样时刻。
                if let stored = codexSeries[key]?.last, abs(stored.sampledAt.timeIntervalSince(point.sampledAt)) < 1 {
                    _ = codexSeries[key]?.popLast()
                }
                codexSeries[key]?.append(point)
            }
        }
        var additions = [SubscriptionHistory.Record]()
        for (name, source, scope) in [("Antigravity", antigravity, antigravityScope), ("Claude", claude, claudeScope)] {
            guard let source, fresh(source.sampledAt) else { continue }
            for quota in source.quotas where !quota.disabled {
                guard let remaining = quota.remainingPercent else { continue }
                let key = UsageRhythmSeriesKey(provider: name, account: scope ?? "unidentified", window: quota.id)
                let point = UsageRhythmPoint(sampledAt: source.sampledAt, remainingPercent: remaining, resetsAt: quota.resetsAt)
                let label = (name == "Antigravity" ? quota.group + " · " : "") + AntigravityPanel.windowTitle(quota)
                input.append((key, label, point))
                if scope != nil { additions.append(.init(key: key, point: point)) }
            }
        }
        var samples = codexSeries
        do {
            let observed = try await subscriptionHistory.record(additions, now: clock)
            samples.merge(observed) { existing, _ in existing }
            subscriptionHistoryError = nil
        } catch {
            subscriptionHistoryError = error.localizedDescription
        }
        let rows = await Task.detached(priority: .utility) { [input, samples] in
            input.map { entry in
                let series = UsageRhythmSeries(key: entry.key, points: samples[entry.key] ?? [entry.point])
                return SubscriptionRow(provider: entry.key.provider, key: entry.key, label: entry.label, point: entry.point,
                                       forecast: UsageRhythm.evaluate(series: series, now: clock, deadline: entry.point.resetsAt, timeZone: zone))
            }
        }.value
        let report = SubscriptionReport(generatedAt: clock, rows: rows)
        subscriptionReport = report
        if monitor != nil { await evening.schedule(report: report) }
    }

    private func refreshRadarIfNeeded() async {
        if radar == nil || Date().timeIntervalSince(radar!.fetchedAt) > 5 * 60 {
            await refreshRadar()
        }
    }
    func refreshRadar() async {
        do { radar = try await RadarData.fetch(); radarError = nil }
        catch { radarError = L("全局雷达更新失败：{{0}}", String(describing: error.localizedDescription)) }
        now = Date()
        await checkReminders()
    }
    func exportHistory() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "codex-quota-history.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(history).write(to: url, options: .atomic)
            exportMessage = L("已导出当前账户的 {{0}} 个采样", String(describing: history.count))
        } catch { exportMessage = L("导出失败：{{0}}", String(describing: error.localizedDescription)) }
    }
}

let ink = ColorTokens()
struct ColorTokens {
    let background = SwiftUI.Color(red: 0.065, green: 0.077, blue: 0.086)
    let panel = SwiftUI.Color(red: 0.105, green: 0.123, blue: 0.133)
    let secondary = SwiftUI.Color(red: 0.70, green: 0.75, blue: 0.76)
    let accent = SwiftUI.Color(red: 0.55, green: 0.91, blue: 0.74)
    let blue = SwiftUI.Color(red: 0.50, green: 0.76, blue: 0.99)
}
import SwiftUI
