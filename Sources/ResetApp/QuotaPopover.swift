import SwiftUI
import Charts
import ResetCore

struct QuotaPopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var releases = GitHubReleaseCheckService.shared
    let openDashboard: () -> Void
    @State private var rangeHours = 168.0
    @State private var historyProvider = "Codex"
    private let blue = ink.accent
    private let muted = ink.secondary
    private let providerOrder = ["Codex", "Claude", "Antigravity"]
    private var analysis: QuotaHistoryAnalysis? {
        guard let window = model.mainWindow, let snapshot = model.snapshot else { return nil }
        return QuotaHistoryAnalysis.analyze(history: model.history, accountKey: snapshot.accountKey,
                                            windowID: window.id, bucketID: window.bucketID,
                                            now: model.now, horizonHours: rangeHours)
    }
    private var showsCompactTemporarySummary: Bool {
        [.upcoming, .observation, .announced].contains(model.extraResetAdvice.state)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                QuotaBrandBadge().frame(width: 26, height: 26)
                Text("Agent uasge Hourglass").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Button {
                    model.page = "dashboard"
                    openDashboard()
                } label: { Image(systemName: "arrow.up.right.square").frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(L("打开完整驾驶舱")).accessibilityLabel(L("打开完整驾驶舱"))
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider().overlay(.white.opacity(0.06))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    globalEventBanner
                    providerOverview
                    if let card = model.imminentCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(L("储备卡还有 {{0}} 到期", L(ResetTimeDisplay.remaining(until: card.expiresAt, now: model.now))),
                                  systemImage: "rectangle.stack.badge.clock")
                                .font(.callout.weight(.medium)).foregroundStyle(.orange)
                            Text(model.autoRedeemEnabled
                                 ? L("已开启临期自动兑换 · {{0}} 开始检查", SubscriptionReport.localStamp(card.expiresAt.addingTimeInterval(-600)))
                                 : L("自动兑换已关闭，可在下方 Codex 深度分析中开启。"))
                            if let result = model.autoRedeemStatus { Text(result) }
                        }.font(.caption).fixedSize(horizontal: false, vertical: true)
                    }
                    if let opportunity = model.geminiOpportunity {
                        Button {
                            model.page = "antigravity"
                            openDashboard()
                        } label: {
                            HStack {
                                Label(opportunity.summary, systemImage: "clock.badge.checkmark")
                                Spacer()
                                Text(L("安排任务")).foregroundStyle(blue)
                                Image(systemName: "chevron.right")
                            }.font(.caption.weight(.medium)).padding(10).popoverCard(blue)
                        }.buttonStyle(.plain)
                    }
                    if !model.hasAnyCurrentProviderReading { quickConnection }
                    if model.mainWindow != nil || model.hasAnyCurrentProviderReading || !model.providerHistorySeries.isEmpty {
                        providerHistoryChart
                    }
                    if let window = model.mainWindow {
                        DisclosureGroup(L("Codex 深度分析")) {
                            if showsCompactTemporarySummary {
                                compactQuotaOverview(window)
                                compactTemporarySummary
                            } else {
                                QuotaOverview(model: model, compact: true)
                                TemporaryResetBanner(advice: model.extraResetAdvice, pace: model.temporaryResetPace,
                                                     window: window, now: model.now,
                                                     observationError: model.radar?.observationError, compact: true,
                                                     bankedCount: model.usableBankedCount, runwayLight: model.menuRunwayLight)
                            }
                            changes
                            BankedResetPanel(model: model, compact: true)
                            ResetScheduleView(window: window, radar: model.radar, now: model.now,
                                              history: model.history, accountKey: model.snapshot?.accountKey,
                                              compact: true, quotaReadingFresh: model.liveRemainingPercent != nil)
                            historicalCycles
                        }.font(.system(size: 11, weight: .medium)).tint(muted).padding(10).popoverCard(blue)
                    }
                    Button {
                        model.page = "subscriptions"
                        openDashboard()
                    } label: {
                        HStack { Label(L("订阅与晚报"), systemImage: "moon.stars"); Spacer(); Image(systemName: "chevron.right") }
                            .padding(11).popoverCard(blue)
                    }.buttonStyle(.plain).font(.system(size: 12))
                    Button(L("打开每小时模型明细 →")) {
                        model.page = "tokens"
                        openDashboard()
                    }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(blue)
                }.padding(14)
            }
            Divider().overlay(.white.opacity(0.06))
            HStack(spacing: 8) {
                Button { Task { await model.refresh() } } label: {
                    Label(model.refreshing ? L("读取中…") : L("刷新"), systemImage: "arrow.clockwise")
                }.disabled(model.refreshing)
                Text(latestProviderSample.map { clock($0) } ?? L("尚无读数"))
                    .font(.caption.monospacedDigit()).foregroundStyle(muted)
                Spacer()
                if let release = releases.availableRelease {
                    Link(L("可更新到 {{0}}", release.version), destination: release.url).foregroundStyle(blue)
                }
                Button(L("退出")) { NSApp.terminate(nil) }
            }.buttonStyle(.plain).font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 420, height: min(695, (NSScreen.main?.visibleFrame.height ?? 900) - 80))
        .foregroundStyle(.white).background(.ultraThinMaterial)
        .background(Color(red: 0.09, green: 0.115, blue: 0.15).opacity(0.8))
        .preferredColorScheme(.dark)
        .task { model.startMonitoring() }
        .environment(\.timeZone, .autoupdatingCurrent)
        .environment(\.locale, AppLanguage.locale)
    }
    private var providerOverview: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("剩余额度")).font(.headline)
                Spacer()
                Text(L("按近 7 天作息预测")).font(.caption).foregroundStyle(muted)
            }
            HStack(spacing: 6) {
                ForEach(providerOrder, id: \.self) { provider in
                    providerCard(provider)
                }
            }
            if historyProvider == "Antigravity" {
                Button(L("查看模型组与空闲会话")) {
                    model.page = "antigravity"
                    openDashboard()
                }.buttonStyle(.plain).foregroundStyle(blue).font(.callout)
            }
            if let row = model.providerSummaryRows[historyProvider] {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.label + " · " + (row.point.resetsAt.map { L("重置时间：") + SubscriptionReport.localStamp($0) } ?? L("重置时间未知")))
                        .foregroundStyle(muted)
                    Text(row.outlook)
                }.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L(model.providerStatusMessage(historyProvider)))
                    .font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder private var globalEventBanner: some View {
        let advice = model.extraResetAdvice
        if [.upcoming, .observation, .announced].contains(advice.state) {
            Button {
                model.page = "radar"
                openDashboard()
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "sparkles").foregroundStyle(Color.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Tibo 重置消息")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        if advice.state == .upcoming, let pace = model.temporaryResetPace, let left = pace.projectedRemainingAtDeadline {
                            Text(L("临时重置前预计剩余 {{0}}%", SubscriptionRow.points(left)))
                                .font(.callout).foregroundStyle(.white)
                            if pace.state == .tooSlow, let multiplier = pace.speedMultiplier {
                                Text(String(format: L("建议加速至 %.2f×"), multiplier)).font(.caption).foregroundStyle(.orange)
                            }
                        } else {
                            Text(advice.summary ?? advice.targetName).font(.caption).foregroundStyle(muted)
                                .lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 2)
                    Text(advice.deadline.map { L(ResetTimeDisplay.remaining(until: $0, now: model.now)) } ?? L("时间未明确"))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color.orange)
                        .lineLimit(1)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.orange.opacity(0.34), lineWidth: 1))
            }.buttonStyle(.plain)
        }
    }
    private func providerCard(_ provider: String) -> some View {
        let row = model.providerSummaryRows[provider]
        let light = row.map(model.runwayLight(for:)) ?? .unknown
        let selected = provider == historyProvider
        return Button {
            historyProvider = provider
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(light.color).frame(width: 6, height: 6)
                    Text(provider).font(.system(size: 12, weight: .semibold))
                }
                Text(row.map { SubscriptionRow.points($0.point.remainingPercent) + "%" } ?? "—")
                    .font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit()
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                    if let reset = row?.point.resetsAt, reset > model.now {
                        Text(span(reset.timeIntervalSince(model.now)))
                    } else {
                        Text("—")
                    }
                }.font(.system(size: 11)).foregroundStyle(muted).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(selected ? blue.opacity(0.10) : ink.panel, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? blue : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(provider)
        .accessibilityValue(row.map { L("剩余 {{0}}", SubscriptionRow.points($0.point.remainingPercent) + "%") + " · " + resetSummary($0) + " · " + $0.outlook } ?? L(model.providerStatusMessage(provider)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func resetSummary(_ row: SubscriptionRow) -> String {
        guard let reset = row.point.resetsAt else { return L("重置时间未知") }
        guard reset > model.now else { return L("重置时间已到，等待新读数。") }
        return L("距重置 {{0}}", L(ResetTimeDisplay.remaining(until: reset, now: model.now)))
            + " · " + SubscriptionReport.localStamp(reset)
    }
    private var providerHistoryChart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("额度轨迹")).font(.headline)
                Spacer()
                Text(historyProvider).font(.caption).foregroundStyle(muted)
            }
            if historyProvider == "Codex", model.mainWindow != nil {
                historyChart
            } else if let series = selectedProviderSeries {
                nonCodexHistoryChart(series)
            } else {
                Text(L("所选提供方还没有历史采样；不会补造过去数据。"))
                    .font(.system(size: 10)).foregroundStyle(muted).padding(.vertical, 22)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(12).popoverCard(blue)
        .onAppear(perform: chooseInitialHistoryProvider)
        .onChange(of: model.hasAnyCurrentProviderReading) { _, _ in chooseInitialHistoryProvider() }
    }
    private var selectedProviderSeries: ProviderHistorySeries? {
        if historyProvider == "Codex", let window = model.mainWindow {
            return model.providerHistorySeries.first { $0.key.provider == "Codex" && $0.key.window == window.id }
        }
        if let row = model.providerSummaryRows[historyProvider] {
            return model.providerHistorySeries.first { $0.key == row.key }
        }
        return model.providerHistorySeries.first { $0.key.provider == historyProvider }
    }
    private func chooseInitialHistoryProvider() {
        guard !model.providerHistorySeries.contains(where: { $0.key.provider == historyProvider }) else { return }
        historyProvider = providerOrder.first(where: { provider in
            model.providerHistorySeries.contains(where: { $0.key.provider == provider })
        }) ?? "Codex"
    }
    private func nonCodexHistoryChart(_ series: ProviderHistorySeries) -> some View {
        let start = model.now.addingTimeInterval(-7 * 24 * 3600)
        let points = series.points.filter { $0.sampledAt >= start && $0.sampledAt <= model.now }
        return VStack(alignment: .leading, spacing: 6) {
            Text(series.label + " · " + L("7 天")).font(.system(size: 11)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    LineMark(x: .value(L("时间"), point.sampledAt), y: .value(L("剩余"), point.remainingPercent),
                             series: .value(L("窗口"), series.key.window))
                        .interpolationMethod(.linear).foregroundStyle(blue).lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value(L("时间"), point.sampledAt), y: .value(L("剩余"), point.remainingPercent))
                        .foregroundStyle(blue).symbolSize(7)
                }
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: start...model.now)
            .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel { if let value = value.as(Int.self) { Text("\(value)%").font(.system(size: 8)).foregroundStyle(muted) } }
            } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.04))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)))
                            .font(.system(size: 10)).foregroundStyle(muted)
                    }
                }
            } }
            .frame(height: 120)
            Text(points.count < 2 ? L("还没有足够样本绘制曲线。") : L("历史只包含本机实际收到的采样。"))
                .font(.system(size: 9)).foregroundStyle(muted)
        }
    }
    private var quickConnection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("首次连接三项服务")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(L("没有额度读数")).font(.system(size: 9)).foregroundStyle(muted)
            }
            quickConnectionRow("Codex", detail: L("先登录本机 Codex CLI，再刷新读取账户额度。")) {
                Task { await model.refresh() }
            } button: {
                Text(model.refreshing ? L("读取中…") : L("刷新"))
            }
            quickConnectionRow("Antigravity", detail: L("请登录 Antigravity CLI 并刷新。")) {
                Task { await model.refreshAntigravity() }
            } button: {
                Text(model.antigravityLoading ? L("读取中…") : L("刷新"))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(L("Claude Code 需显式开启状态栏桥接；现有命令会保留，并在写入前备份设置。"))
                    .font(.system(size: 9)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await model.connectClaudeBridge() }
                } label: {
                    Label(model.claudeBridgeConnecting ? L("连接中…") : L("连接 Claude Code 状态栏"), systemImage: "link")
                        .font(.system(size: 10, weight: .medium))
                }.buttonStyle(.plain).foregroundStyle(blue).disabled(model.claudeBridgeConnecting)
                if let message = model.claudeBridgeMessage {
                    Text(L(message)).font(.system(size: 9)).foregroundStyle(muted).textSelection(.enabled)
                }
            }.padding(.horizontal, 9).padding(.vertical, 7)
        }
        .padding(12).popoverCard(blue)
    }
    private func quickConnectionRow<Label: View>(_ provider: String, detail: String,
                                                  action: @escaping () -> Void,
                                                  @ViewBuilder button: () -> Label) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(provider).font(.system(size: 10, weight: .semibold))
                Text(detail).font(.system(size: 9)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(action: action, label: button).buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(blue)
        }.padding(.horizontal, 9).padding(.vertical, 7)
    }
    private var latestProviderSample: Date? {
        model.currentSubscriptionRows.map(\.point.sampledAt).max() ?? model.snapshot?.sampledAt
    }
    private func compactQuotaOverview(_ window: QuotaWindow) -> some View {
        let deadlineSource = model.menuDeadlineExplanation ?? L("暂无有效未来截止")
        let stale = model.snapshot != nil && model.liveRemainingPercent == nil
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                QuotaFlowView(remainingPercent: model.liveRemainingPercent,
                              ratePerHour: stale ? nil : model.menuPace?.recentRatePerHour,
                              stale: stale, announced: true, showsReadout: false,
                              runwayLight: model.menuRunwayLight)
                    .frame(width: 62, height: 62).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("当前剩余")).font(.system(size: 10)).foregroundStyle(muted)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(model.liveRemainingPercent.map { String(format: "%.1f", $0) } ?? "—")
                            .font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundStyle(model.liveRemainingPercent == nil ? muted : .white).lineLimit(1).minimumScaleFactor(0.7)
                        Text("%").font(.system(size: 16, weight: .light)).foregroundStyle(muted)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(L("最近截止")).font(.system(size: 10)).foregroundStyle(muted)
                    Text(model.menuDeadlineHours ?? "—").font(.system(size: 17, weight: .medium, design: .monospaced))
                        .monospacedDigit().foregroundStyle(model.menuDeadline == nil ? muted : .white)
                    Text(deadlineSource).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 180, alignment: .trailing)
                }
            }
            if let deadline = model.menuDeadline {
                HStack {
                    Spacer(minLength: 0)
                    Text(L("截止 {{0}} · 本地时间", String(describing: stamp(deadline))))
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(muted).lineLimit(1)
                }
            }
            PaceRideView(pace: model.menuPace, targetLabel: deadlineSource, compact: true,
                         bankedCount: model.usableBankedCount, quotaRemaining: model.liveRemainingPercent,
                         quotaStale: stale, runwayLight: model.menuRunwayLight)
            DisclosureGroup(L("额度概览")) {
                QuotaOverview(model: model, compact: true).padding(.top, 6)
            }.font(.system(size: 11, weight: .medium)).tint(muted)
        }
        .padding(12)
        .background(ink.panel, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.07), lineWidth: 1))
    }
    private var compactTemporarySummary: some View {
        let advice = model.extraResetAdvice
        let heading: String = switch advice.state {
        case .upcoming: L("临时重置承诺")
        case .observation: L("临时重置目标正在观察中")
        case .announced: L("临时重置已有公告，时间未知")
        case .elapsed: L("公告目标时间已过，等账户读数确认")
        case .recent: L("站点刚确认临时重置")
        case .stale: L("临时重置公告数据过期")
        case .waiting, .unknown: L("临时重置状态未知")
        }
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Color(red: 1.0, green: 0.62, blue: 0.25)).frame(width: 7, height: 7)
                Text(heading).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Spacer(minLength: 4)
                if let deadline = advice.deadline {
                    Text(L(ResetTimeDisplay.remaining(until: deadline, now: model.now)))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .monospacedDigit().foregroundStyle(Color(red: 1.0, green: 0.68, blue: 0.34)).lineLimit(1)
                } else {
                    Text(L("时间未明确")).font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
                }
            }
            HStack(spacing: 8) {
                if let deadline = advice.deadline {
                    Text(L("目标 {{0}} · 本地时间", String(describing: stamp(deadline))))
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(muted).lineLimit(1)
                } else if let announcedAt = advice.announcementAt {
                    Text(L("公告 {{0}}", String(describing: stamp(announcedAt))))
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let sourceURL = advice.sourceURL {
                    Link(L("查看来源 ↗"), destination: sourceURL).font(.system(size: 10, weight: .medium)).foregroundStyle(blue).fixedSize()
                }
            }
            if let summary = advice.summary, !summary.isEmpty {
                Text(summary).font(.system(size: 11)).foregroundStyle(muted).lineLimit(1).truncationMode(.tail)
            }
            Text(advice.state == .recent
                 ? L("“已确认”仅指站点确认；个人账户是否到账，以本机 Codex 额度读数为准。")
                 : L("此目标不保证个人账户在该时间到账；正常订阅重置也可能更早。"))
                .font(.system(size: 10)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(L("公告详情与来源依据")) {
                TemporaryResetBanner(advice: advice, pace: model.temporaryResetPace,
                                     window: model.mainWindow, now: model.now,
                                     observationError: model.radar?.observationError, compact: true,
                                     bankedCount: model.usableBankedCount, runwayLight: model.menuRunwayLight)
                    .padding(.top, 6)
            }.font(.system(size: 11, weight: .medium)).tint(muted)
        }
        .padding(12)
        .background(Color(red: 0.15, green: 0.115, blue: 0.075), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.26), lineWidth: 1))
    }
    var historicalCycles: some View {
        DisclosureGroup(L("过去几个额度周期")) {
            let previous = Array((analysis?.cycles ?? []).filter { !$0.isCurrent && ($0.initialUsedPercent > 0 || $0.finalUsedPercent > 0) }.suffix(3).reversed())
            if previous.isEmpty {
                Text(L("还未观测到过去周期；已开始记录本周期，不补造历史。"))
                    .font(.system(size: 12)).foregroundStyle(muted)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(previous, id: \.id) { cycle in
                        HStack(spacing: 12) {
                            Text("\(shortDate(cycle.firstSeen)) → \(shortDate(cycle.lastSeen))")
                                .font(.system(size: 12, design: .monospaced))
                            Text(L("观测 {{0}}", String(describing: span(cycle.lastSeen.timeIntervalSince(cycle.firstSeen)))))
                                .font(.system(size: 12)).foregroundStyle(muted)
                            GeometryReader { proxy in
                                Capsule().fill(blue.opacity(0.6)).frame(width: proxy.size.width * cycle.observedConsumptionPercent / 100)
                            }.frame(height: 6)
                            Text(L("增用 {{0}}%", String(describing: number(cycle.observedConsumptionPercent))))
                                .font(.system(size: 12, weight: .medium)).fixedSize()
                        }
                    }
                    Text(L("记录为已观测区间；回补或重锚会分段，区间长度可能不同。"))
                        .font(.system(size: 12)).foregroundStyle(muted)
                }
            }
        }.font(.system(size: 12, weight: .medium)).tint(muted)
    }

    var extraResetCard: some View {
        let advice = ExtraResetAdvice.evaluate(model.radar, now: model.now)
        let title: String = switch advice.state {
        case .upcoming: L("额外重置窗口已公布")
        case .observation: L("临时重置目标正在观察中")
        case .announced: L("临时重置已有公告，时间未知")
        case .elapsed: L("公告目标时间已过，等账户读数确认")
        case .recent: L("站点刚确认额外重置，先看账户是否到账")
        case .waiting: L("额外重置：等待新的公告信号")
        case .stale: L("额外重置雷达已过期")
        case .unknown: L("额外重置状态未知")
        }
        let deadlineDetail: String? = switch advice.state {
        case .upcoming: advice.deadline.map { L("站点窗口截止 {{0}}；到账前留好正常额度。", String(describing: stamp($0))) }
        case .observation: advice.deadline.map { L("站点观察目标 {{0}}；不保证账户在此时到账。", String(describing: stamp($0))) }
        case .elapsed: advice.deadline.map { L("目标时间 {{0}} 已过；等待账户读数确认。", String(describing: stamp($0))) }
        case .announced: L("公告有了，截止时间未明确。")
        case .recent: L("站点刚确认；以账户读数验证到账。")
        case .waiting: L("当前没有有效的新公告。")
        case .stale: L("雷达数据过期，刷新后再判断。")
        case .unknown: L("尚无有效的雷达数据。")
        }
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(blue)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12, weight: .medium))
                if let deadlineDetail { Text(deadlineDetail).font(.system(size: 12)).foregroundStyle(muted) }
            }
            Spacer()
        }.padding(.horizontal, 4)
    }
    private var historyChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(L("时间范围"), selection: $rangeHours) {
                Text("1h").tag(1.0); Text("6h").tag(6.0); Text("24h").tag(24.0); Text(L("1周")).tag(168.0); Text(L("1月")).tag(720.0); Text(L("1年")).tag(8760.0)
            }.labelsHidden().pickerStyle(.segmented).tint(ink.accent)
            VStack(alignment: .leading, spacing: 8) {
                let points = analysis?.points ?? []
                let axisDates = (0...3).map { model.now.addingTimeInterval(-rangeHours * 3600 * Double(3 - $0) / 3) }
                Chart {
                    ForEach(points, id: \.id) { point in
                        LineMark(x: .value(L("时间"), point.sampledAt), y: .value(L("剩余"), point.remainingPercent), series: .value(L("观测段"), point.segmentID))
                            .interpolationMethod(.stepEnd).foregroundStyle(blue).lineStyle(StrokeStyle(lineWidth: 2.5))
                        PointMark(x: .value(L("时间"), point.sampledAt), y: .value(L("剩余"), point.remainingPercent)).foregroundStyle(blue).symbolSize(8)
                    }
                }.chartYScale(domain: 0...100)
                    .chartXScale(domain: model.now.addingTimeInterval(-rangeHours * 3600)...model.now,
                                 range: .plotDimension(startPadding: 12, endPadding: 28))
                    .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { value in AxisGridLine().foregroundStyle(.white.opacity(0.10)); AxisValueLabel { if let n = value.as(Int.self) { Text("\(n)%").font(.system(size: 9, design: .monospaced)).foregroundStyle(muted) } } } }
                    .chartXAxis { AxisMarks(values: axisDates) { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.055))
                        if let date = value.as(Date.self) {
                            let anchor: UnitPoint = abs(date.timeIntervalSince(model.now)) < 1 ? .topTrailing
                                : abs(date.timeIntervalSince(axisDates[0])) < 1 ? .topLeading : .top
                            AxisValueLabel(anchor: anchor) {
                                Text(date.formatted((rangeHours > 24 ? Date.FormatStyle.dateTime.month().day() : .dateTime.hour().minute()).locale(AppLanguage.locale)))
                                    .font(.system(size: 9, design: .monospaced)).foregroundStyle(muted)
                            }
                        }
                    } }
                    .frame(height: 150)
                HStack(alignment: .firstTextBaseline) {
                    Text(L("采样点") + "  " + String(points.count))
                    Spacer()
                    if let change = analysis?.maximumDrop {
                        Text(L("最大区间下降") + "  −" + String(format: "%.1f%%", change.dropPercent)
                             + " / " + L("{{0}} 分钟", String(format: "%.0f", change.intervalMinutes)))
                    }
                }.font(.caption.monospacedDigit()).foregroundStyle(muted)
                if points.isEmpty {
                    Text(L("所选范围内暂无采样。历史从本机首次记录开始，不回填过去数据。"))
                        .font(.system(size: 9)).foregroundStyle(muted)
                }
            }
        }
    }
    var changes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("最近额度变化")).font(.system(size: 15, weight: .bold))
            let records = Array((analysis?.recentChanges ?? []).prefix(8))
            if records.isEmpty { Text(L("所选范围内尚未观测到额度变化。")).font(.system(size: 11)).foregroundStyle(muted) }
            ForEach(records, id: \.id) { change in
                HStack(spacing: 12) {
                    Text(clock(change.sampledAt)).font(.system(size: 11, design: .monospaced)).foregroundStyle(muted)
                    Text(L("周")).font(.system(size: 10, weight: .medium)).foregroundStyle(blue)
                    Spacer()
                    if change.kind == .consumption {
                        Text("−\(String(format: "%.1f", change.dropPercent))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                    } else { Text(L("回补 / 重锚")).font(.system(size: 11, weight: .medium)).foregroundStyle(blue) }
                    Text(L("{{0}} 分钟", String(describing: String(format: "%.0f", change.intervalMinutes)))).font(.system(size: 10)).foregroundStyle(muted).frame(width: 70, alignment: .trailing)
                }
            }
            Text(L("记录为相邻采样区间内变化，不推断具体消耗发生时刻或模型。")).font(.system(size: 9)).foregroundStyle(muted).lineSpacing(3)
        }.padding(.horizontal, 3)
    }
    func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "HH:mm zzz"
        return formatter.string(from: date)
    }
    func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "MM/dd"
        return formatter.string(from: date)
    }
    func span(_ interval: TimeInterval) -> String { interval >= 86400 ? String(format: L("%.1f天"), interval / 86400) : String(format: "%.1fh", interval / 3600) }
}
extension View {
    func popoverCard(_ accent: Color) -> some View {
        background(LinearGradient(colors: [.white.opacity(0.075), .white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(accent.opacity(0.22), lineWidth: 1))
    }
}
