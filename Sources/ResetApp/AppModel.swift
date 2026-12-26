import Foundation
import Combine
import ResetCore
import AppKit

struct ProviderHistorySeries: Identifiable, Sendable {
    let key: UsageRhythmSeriesKey
    let label: String
    let points: [UsageRhythmPoint]
    var id: UsageRhythmSeriesKey { key }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot: QuotaSnapshot?
    @Published var history: [QuotaSnapshot] = []
    @Published var selectedWindowID: String?
    @Published var refreshing = false
    @Published var error: String?
    @Published var bankedResets: BankedResetSnapshot?
    @Published var bankedError: String?
    @Published private(set) var redemptionScope: String?
    @Published private var receiptError: String?
    @Published private var redemptionReceipt: BankedRedemptionReceipt?
    var autoRedeemStatus: String? {
        if let receiptError { return L(receiptError) }
        guard let receipt = redemptionReceipt, now.timeIntervalSince(receipt.checkedAt) < 86400 else { return nil }
        return SubscriptionReport.localStamp(receipt.checkedAt) + " · " + L(receipt.messageKey(at: now))
    }
    private func recordRedemption(_ receipt: BankedRedemptionReceipt) {
        guard let preference = autoRedeemPreference, autoRedeemEnabled else { return }
        receiptError = nil
        redemptionReceipt = receipt
        guard receipt.state != .checking else { return }
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(receipt), forKey: preference + ".lastResult")
        } catch { receiptError = "无法保存自动兑换记录。" }
        if receipt.applied {
            Task { await reminders.notifyRedemption(receipt) }
        }
    }
    private var autoRedeemPreference: String? {
        guard let redemptionScope, let accountKey = snapshot?.accountKey else { return nil }
        return "autoRedeemExpiringCard.v1." + accountKey + "." + redemptionScope
    }
    var canConfigureAutoRedeem: Bool { autoRedeemPreference != nil }
    var autoRedeemEnabled: Bool {
        guard let autoRedeemPreference else { return false }
        return UserDefaults.standard.bool(forKey: autoRedeemPreference)
    }
    private lazy var autoRedeemer = BankedAutoRedeemer(
        report: { [weak self] in self?.recordRedemption($0) },
        refresh: { [weak self] in self?.refreshAfterRedemption() })
    private var wakeObserver: AnyCancellable?
    private var redemptionReadbackPending = false

    func setAutoRedeemEnabled(_ enabled: Bool) {
        guard let autoRedeemPreference else { return }
        objectWillChange.send()
        UserDefaults.standard.set(enabled, forKey: autoRedeemPreference)
        redemptionReceipt = nil
        scheduleAutoRedeem()
    }
    private func scheduleAutoRedeem() {
        guard monitoringEnabled else { return }
        autoRedeemer.update(scope: autoRedeemEnabled ? redemptionScope : nil, snapshot: bankedResets)
    }
    private func refreshAfterRedemption() {
        if refreshing { redemptionReadbackPending = true }
        else { Task { await refresh() } }
    }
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
    @Published private(set) var claudeBridgeConnecting = false
    @Published private(set) var claudeBridgeMessage: String?
    @Published private(set) var subscriptionReport: SubscriptionReport?
    @Published private(set) var subscriptionHistoryError: String?
    @Published private(set) var providerHistorySeries: [ProviderHistorySeries] = []
    private var claudeScope: String?
    private var antigravityScope: String?
    private let subscriptionHistory = SubscriptionHistory()
    let evening = EveningNotification()
    let antigravityReview = AntigravityReview()
    var geminiOpportunity: GeminiOpportunity? {
        guard let antigravity else { return nil }
        return GeminiOpportunity.evaluate(snapshot: antigravity, rows: currentSubscriptionRows, now: now)
    }
    var imminentCard: BankedResetCard? {
        guard usableBankedCount > 0, let bankedResets else { return nil }
        return bankedResets.cards.filter { (0...1800).contains($0.expiresAt.timeIntervalSince(now)) && $0.expiresAt > now }
            .min(by: { $0.expiresAt < $1.expiresAt })
    }
    @Published private(set) var antigravityUsesCLI = false
    private var antigravitySession: String?
    private var antigravityLedger = AntigravityAlertLedger()
    private let tokenReader = LocalTokenUsageReader()
    let reminders = ResetNotificationController()
    private var monitor: Task<Void, Never>?
    private let monitoringEnabled: Bool
    init(monitoringEnabled: Bool = true) { self.monitoringEnabled = monitoringEnabled }
    func startMonitoring() {
        guard monitoringEnabled, monitor == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.autoRedeemer.schedule()
                    await self?.refresh()
                }
            }
        monitor = Task {
            Task { await reminders.start(requestEveningPermission: evening.enabled) }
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
    var currentSubscriptionRows: [SubscriptionRow] {
        (subscriptionReport?.rows ?? []).filter {
            (-1...600).contains(now.timeIntervalSince($0.point.sampledAt))
        }
    }
    var providerSummaryRows: [String: SubscriptionRow] {
        Dictionary(uniqueKeysWithValues: SubscriptionReport.providers.compactMap { provider in
            if provider == "Codex", liveRemainingPercent != nil,
               let window = mainWindow,
               let primary = currentSubscriptionRows.first(where: { $0.provider == provider && $0.key.window == window.id }) {
                return (provider, primary)
            }
            guard let row = currentSubscriptionRows.filter({ $0.provider == provider })
                .sorted(by: providerRowPrecedes).first else { return nil }
            return (provider, row)
        })
    }
    var hasAnyCurrentProviderReading: Bool { !currentSubscriptionRows.isEmpty }

    func providerStatusMessage(_ provider: String) -> String {
        switch provider {
        case "Claude": claudeError ?? L("尚无有效读数")
        case "Antigravity": antigravityError ?? L("尚无有效读数")
        default: error ?? (refreshing ? L("正在读取…") : L("尚无有效读数"))
        }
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
            case .bankedCard: L("储备卡兑换截止")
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
    private var menuFallbackRow: SubscriptionRow? {
        guard liveRemainingPercent == nil else { return nil }
        return currentSubscriptionRows.filter { $0.provider != "Codex" }.sorted(by: providerRowPrecedes).first
    }
    private func providerRowPrecedes(_ lhs: SubscriptionRow, _ rhs: SubscriptionRow) -> Bool {
        let leftReset = lhs.point.resetsAt.flatMap { $0 > now ? $0 : nil }
        let rightReset = rhs.point.resetsAt.flatMap { $0 > now ? $0 : nil }
        if let leftReset, let rightReset, leftReset != rightReset { return leftReset < rightReset }
        if leftReset != nil && rightReset == nil { return true }
        if leftReset == nil && rightReset != nil { return false }
        let leftRank = providerRiskRank(lhs), rightRank = providerRiskRank(rhs)
        if leftRank != rightRank { return leftRank > rightRank }
        if let left = lhs.forecast.estimatedExhaustionAt, let right = rhs.forecast.estimatedExhaustionAt, left != right {
            return left < right
        }
        if let left = lhs.point.resetsAt, let right = rhs.point.resetsAt, left != right { return left < right }
        return lhs.point.remainingPercent < rhs.point.remainingPercent
    }
    private func providerRiskRank(_ row: SubscriptionRow) -> Int {
        if row.point.remainingPercent <= 0 || row.forecast.deadlineStatus == .short { return 3 }
        if row.forecast.deadlineStatus == .unknown && row.point.remainingPercent <= 20 { return 2 }
        if row.forecast.deadlineStatus == .enough && row.forecast.state == .qualified { return 2 }
        if row.forecast.deadlineStatus == .enough { return 1 }
        return 0
    }
    func runwayLight(for row: SubscriptionRow) -> DeadlinePace.RunwayLight {
        if row.point.remainingPercent <= 0 || row.forecast.deadlineStatus == .short { return .red }
        if row.forecast.deadlineStatus == .enough {
            return row.forecast.state == .qualified ? .yellow : .green
        }
        if row.point.remainingPercent <= 20 { return .yellow }
        return .unknown
    }
    private var codexRunwayLight: DeadlinePace.RunwayLight {
        return menuPace?.runwayLight ?? .unknown
    }
    var menuRunwayLight: DeadlinePace.RunwayLight {
        if let remaining = liveRemainingPercent {
            if remaining <= 0 { return .red }
            if codexRunwayLight != .unknown { return codexRunwayLight }
            return remaining <= 20 ? .yellow : .unknown
        }
        if let row = menuFallbackRow { return runwayLight(for: row) }
        return .unknown
    }
    private var menuRunwayExplanation: String {
        if let remaining = liveRemainingPercent {
            if remaining <= 0 { return L("红灯：Codex 本轮额度已用尽，等待账户重置。") }
            if codexRunwayLight != .unknown { return codexRunwayLight.explanation }
            if remaining <= 20 { return L("黄灯：Codex 本轮剩余不高（20% 或更低）；是否能撑到重置仍以有效速度样本为准。") }
            return DeadlinePace.RunwayLight.unknown.explanation
        }
        guard let row = menuFallbackRow else { return DeadlinePace.RunwayLight.unknown.explanation }
        if row.point.remainingPercent <= 0 { return L("红灯：该提供方额度已用尽，等待重置。") }
        if row.forecast.deadlineStatus == .short { return L("红灯：7 天消耗模式预计在重置前用尽该提供方额度。") }
        if row.forecast.deadlineStatus == .enough {
            return row.forecast.state == .qualified
                ? L("黄灯：7 天历史覆盖不完整，预测含有粗估。")
                : L("绿灯：按 7 天消耗模式，预计能撑到该提供方重置。")
        }
        if row.point.remainingPercent <= 20 { return L("黄灯：该提供方剩余不高（20% 或更低）；查看重置倒计时。") }
        return DeadlinePace.RunwayLight.unknown.explanation
    }
    var menuBarTitle: String {
        if let remaining = liveRemainingPercent { return number(remaining) + "%" + menuDeadlineSuffix }
        guard let row = menuFallbackRow else { return "—%" }
        let deadline = row.point.resetsAt.flatMap { $0 > now ? " " + remainingDuration(until: $0) : nil } ?? ""
        return number(row.point.remainingPercent) + "%" + deadline
    }
    var menuBarHelp: String {
        if let row = menuFallbackRow {
            var lines = ["\(row.provider) · \(row.label) · " + L("剩余 {{0}}", SubscriptionRow.points(row.point.remainingPercent) + "%")]
            if let reset = row.point.resetsAt {
                if reset > now {
                    lines.append(L("重置时间：") + SubscriptionReport.localStamp(reset) + L(" · 本地时间"))
                    lines.append(L("距重置：") + L(ResetTimeDisplay.remaining(until: reset, now: now)))
                } else { lines.append(L("重置时间已到，等待新读数。")) }
            }
            lines.append(L("7 天历史投影：") + row.outlook)
            lines.append(menuRunwayExplanation)
            return lines.joined(separator: "\n")
        }
        guard let window = mainWindow, let snapshot else {
            if let snapshot, now.timeIntervalSince(snapshot.sampledAt) > 600 {
                return L("最近的 Codex 读数已过期，正在寻找可用的其他提供方读数；点击打开额度面板。")
            }
            return L("尚无账户额度读数；点击打开额度面板。")
        }
        let fresh = snapshot.sampledAt <= now && now.timeIntervalSince(snapshot.sampledAt) <= 600
        var lines = [L("当前本轮剩余：") + number(100 - window.usedPercent) + "%" + (fresh ? "" : L("（上次读数已过期；状态栏暂不显示当前额度）"))]
        lines.append(menuRunwayExplanation)
        if let target = menuDeadline {
            lines.append(L("预测目标：") + (menuDeadlineExplanation ?? "") + " · " + L(ResetTimeDisplay.local(target)) + L(" 本地时间"))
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
        if usableBankedCount > 0 { lines.append(L("另有 {{0}} 张储备卡；不计入本轮预计余量。下拉查看到期与衔接安排。", String(describing: usableBankedCount))) }
        return lines.joined(separator: "\n")
    }
    private func remainingDuration(until deadline: Date) -> String {
        let hours = max(0, deadline.timeIntervalSince(now) / 3600)
        if hours > 48 { return String(format: L("%.1f天"), hours / 24) }
        return hours < 0.05 ? "<0.1h" : String(format: "%.1fh", hours)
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
        defer {
            refreshing = false
            now = Date()
            if redemptionReadbackPending {
                redemptionReadbackPending = false
                Task { await refresh() }
            }
        }
        async let tokenRefresh: Void = refreshTokens()
        async let radarRefresh: Void = refreshRadarIfNeeded()
        async let claudeRefresh: Void = refreshClaude()
        async let antigravityRefresh: Void = readAntigravity()
        var failureStage = L("额度读取失败")
        do {
            let usage = try await Task.detached { try CodexAppServerClient().fetchAccountUsage() }.value
            let live = usage.snapshot
            // Publish only a successfully fetched account. Old account history never mixes in.
            if snapshot?.accountKey != live.accountKey || redemptionScope != usage.redemptionScope {
                bankedResets = nil
                bankedError = nil
                receiptError = nil
                redemptionReceipt = nil
                autoRedeemer.update(scope: nil, snapshot: nil)
            }
            redemptionScope = usage.redemptionScope
            snapshot = live
            if redemptionReceipt == nil, let key = autoRedeemPreference,
               let data = UserDefaults.standard.data(forKey: key + ".lastResult") {
                do { redemptionReceipt = try JSONDecoder().decode(BankedRedemptionReceipt.self, from: data) }
                catch { receiptError = "无法读取自动兑换记录。" }
            }
            if !live.windows.contains(where: { $0.id == selectedWindowID }) {
                selectedWindowID = live.windows.first(where: { $0.bucketID == "codex" && $0.durationMinutes == 10080 })?.id
                    ?? live.windows.first(where: { $0.bucketID == "codex" })?.id
                    ?? live.windows.first?.id
            }
            if let banked = usage.banked {
                bankedResets = banked
                bankedError = nil
            } else {
                do { bankedResets = try await BankedResetReader().read(accountKey: live.accountKey); bankedError = nil }
                catch { bankedError = L("储备重置卡读取失败：{{0}}", String(describing: error.localizedDescription)) }
            }
            scheduleAutoRedeem()
            failureStage = L("额度已读取，但历史保存失败")
            // JSON 读写在后台执行；复用成功落盘的结果，避免再次读取整个文件。
            history = try await Task.detached {
                try QuotaHistoryStore().append(live).filter { $0.accountKey == live.accountKey }
            }.value
            error = nil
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
        await reminders.reconcile(reminder, now: currentTime, runwayLight: codexRunwayLight)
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
        guard !antigravityLoading, !refreshing else { return }
        await readAntigravity()
        await updateSubscriptionReport()
        now = Date()
    }

    private func readAntigravity() async {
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
            antigravityUsesCLI = reading.session == AntigravityCLI.session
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
        } catch is CancellationError {
            return
        } catch {
            antigravity = nil
            antigravityScope = nil
            antigravityUsesCLI = false
            antigravityError = AntigravityClient.issue(error)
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

    /// Explicit opt-in: adds the documented Claude Code status-line capture hook and preserves its existing command.
    func connectClaudeBridge() async {
        guard !claudeBridgeConnecting else { return }
        claudeBridgeConnecting = true
        claudeBridgeMessage = nil
        defer { claudeBridgeConnecting = false }
        do {
            try await Task.detached { try ClaudeSubscriptionClient.enableBridge() }.value
            claudeBridgeMessage = L("已连接。在 Claude Code 中进行下一次对话后，这里会显示订阅额度。")
            await refresh()
        } catch {
            claudeBridgeMessage = SubscriptionReport.claudeMessage(error)
        }
    }

    /// Used only by deterministic presentation proofs; it does not read or write account settings or history files.
    func setPresentationProviders(claude: AntigravityQuotaSnapshot,
                                  antigravity: AntigravityQuotaSnapshot,
                                  rows: [SubscriptionRow], series: [ProviderHistorySeries], usesCLI: Bool = false) {
        antigravityUsesCLI = usesCLI
        self.claude = claude
        self.antigravity = antigravity
        subscriptionReport = SubscriptionReport(generatedAt: now, rows: rows)
        providerHistorySeries = series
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
        providerHistorySeries = input.map { entry in
            ProviderHistorySeries(key: entry.key, label: entry.label,
                                  points: (samples[entry.key] ?? [entry.point]).sorted { $0.sampledAt < $1.sampledAt })
        }
        let report = SubscriptionReport(generatedAt: clock, rows: rows)
        subscriptionReport = report
        if monitor != nil {
            await evening.schedule(report: report)
            let opportunity = antigravity.flatMap { GeminiOpportunity.evaluate(snapshot: $0, rows: rows, now: clock) }
            await reminders.reconcileGemini(opportunity)
        }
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
