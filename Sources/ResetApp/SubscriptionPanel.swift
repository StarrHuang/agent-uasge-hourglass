import SwiftUI
import ResetCore

/// 按订阅展示真实余量和截至各自重置时的预计需求。
struct SubscriptionPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var evening: EveningNotification
    @State private var connecting = false
    @State private var connectionMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $evening.enabled) {
                    Label(L("当地时间 22:00 · 额度晚报"), systemImage: "moon.stars.fill")
                        .font(.headline)
                }.toggleStyle(.switch).tint(ink.accent)
                    .onChange(of: evening.enabled) { _, enabled in
                        guard enabled else { return }
                        Task {
                            await model.reminders.enableSystemNotifications()
                            if let report = model.subscriptionReport { await evening.schedule(report: report) }
                        }
                    }
                if evening.enabled, let issue = evening.issue {
                    Text(issue).font(.caption).foregroundStyle(.orange)
                    Button(L("检查通知权限")) {
                        Task {
                            await model.reminders.enableSystemNotifications()
                            if let report = model.subscriptionReport { await evening.schedule(report: report) }
                        }
                    }
                } else if evening.enabled, let date = evening.nextDate {
                    Text(L("下次通知 {{0}} · {{1}}", SubscriptionReport.localStamp(date), TimeZone.current.identifier))
                        .font(.caption).foregroundStyle(ink.secondary)
                }
                Text(L("按近 7 天当地各小时的实测消耗预测到重置时的余量。连续采样且无消耗的时段计作安静时段，离线空档留空。"))
                    .font(.callout).foregroundStyle(ink.secondary)
            }.padding(16).card()
            if let issue = model.subscriptionHistoryError {
                Text(L("订阅历史读取或保存失败：{{0}}", issue)).foregroundStyle(.orange)
            }
            ForEach(SubscriptionReport.providers, id: \.self) { provider in
                VStack(alignment: .leading, spacing: 11) {
                    Text(provider).font(.title3.weight(.semibold))
                    let rows = model.subscriptionReport?.rows.filter { $0.provider == provider && (-1...600).contains(model.now.timeIntervalSince($0.point.sampledAt)) } ?? []
                    if rows.isEmpty {
                        Text(provider == "Claude" ? model.claudeError.map { L($0) } ?? L("尚无有效读数")
                             : provider == "Antigravity" ? model.antigravityError.map { L($0) } ?? L("尚无有效读数")
                             : model.error ?? L("尚无有效读数"))
                            .font(.callout).foregroundStyle(ink.secondary).textSelection(.enabled)
                    }
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(row.label).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(L("剩余 {{0}}", SubscriptionRow.points(row.point.remainingPercent) + "%"))
                                    .font(.headline.monospacedDigit()).foregroundStyle(ink.accent)
                            }
                            Text(row.outlook).font(.callout)
                                .foregroundStyle(row.forecast.deadlineStatus == .short ? Color.orange : Color.white)
                            if row.forecast.deadlineStatus == .short, let exhaustion = row.forecast.estimatedExhaustionAt,
                               row.point.remainingPercent > 0 {
                                Text(L("预计耗尽 {{0}}", SubscriptionReport.localStamp(exhaustion)))
                                    .font(.caption).foregroundStyle(.orange)
                            }
                            if let reset = row.point.resetsAt {
                                Text(L("重置 {{0}} · 采样 {{1}}（当地时间）", SubscriptionReport.localStamp(reset),
                                       SubscriptionReport.localStamp(row.point.sampledAt))).font(.caption).foregroundStyle(ink.secondary)
                            }
                            if let busy = row.forecast.hourlyProfiles.filter({ ($0.burnPercentPerHour ?? 0) > 0 })
                                .max(by: { ($0.burnPercentPerHour ?? 0) < ($1.burnPercentPerHour ?? 0) }),
                               let quiet = row.forecast.hourlyProfiles.filter({ $0.burnPercentPerHour != nil })
                                .min(by: { ($0.burnPercentPerHour ?? 0) < ($1.burnPercentPerHour ?? 0) }),
                               busy.burnPercentPerHour != quiet.burnPercentPerHour {
                                Text(L("最忙 {{0}} · 最闲 {{1}}", String(format: "%02d:00", busy.localHour),
                                       String(format: "%02d:00", quiet.localHour))).font(.caption).foregroundStyle(ink.secondary)
                            }
                        }
                        if row.id != rows.last?.id { Divider() }
                    }
                    if rows.contains(where: { $0.key.account.contains("session:") }) {
                        Text(L("此来源仅识别当前会话，七天预测使用该会话内的记录。"))
                            .font(.caption).foregroundStyle(ink.secondary)
                    }
                    if provider == "Claude" {
                        Button(L("连接 Claude Code 状态栏")) {
                            connecting = true
                            Task {
                                defer { connecting = false }
                                do {
                                    try await Task.detached { try ClaudeSubscriptionClient.enableBridge() }.value
                                    connectionMessage = L("已连接。在 Claude Code 中进行下一次对话后，这里会显示订阅额度。")
                                    await model.refresh()
                                } catch { connectionMessage = SubscriptionReport.claudeMessage(error) }
                            }
                        }.disabled(connecting)
                        if let connectionMessage { Text(connectionMessage).font(.caption).foregroundStyle(ink.secondary) }
                    }
                    if provider == "Antigravity" {
                        Button(L("查看模型组与空闲会话")) { model.page = "antigravity" }
                    }
                    if provider == "Claude" || provider == "Antigravity" {
                        SubscriptionProfileSettings(provider: provider)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }
}

/// 用户显式指定同一订阅时，额度历史才能跨匿名会话衔接。
private struct SubscriptionProfileSettings: View {
    let provider: String
    @AppStorage private var saved: String
    @State private var draft = ""
    init(provider: String) {
        self.provider = provider
        _saved = AppStorage(wrappedValue: "", provider == "Claude" ? "claudeRhythmProfile" : "antigravityRhythmProfile")
    }

    var body: some View {
        DisclosureGroup(L("跨会话统计同一订阅")) {
            VStack(alignment: .leading, spacing: 7) {
                Text(L("多次对话使用同一订阅时，可指定一个标签。换账户时更换标签，留空则按会话分开。"))
                    .font(.caption).foregroundStyle(ink.secondary)
                HStack {
                    TextField(L("订阅标签"), text: $draft).textFieldStyle(.roundedBorder)
                    Button(L("保存")) {
                        saved = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft = saved
                    }.disabled(draft == saved)
                }
            }.padding(.top, 5)
        }.onAppear { draft = saved }
    }
}
