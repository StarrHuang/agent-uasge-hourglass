import SwiftUI
import ResetCore

/// 单独呈现共享额度，不与 Codex 的额度或 token 历史合并。
struct AntigravityPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let opportunity = model.geminiOpportunity {
                VStack(alignment: .leading, spacing: 6) {
                    Label(opportunity.summary, systemImage: "clock.badge.checkmark")
                        .font(.headline).foregroundStyle(ink.accent)
                    Text(opportunity.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).card()
            }
            if model.antigravityUsesCLI || model.antigravityReview.busy || model.antigravityReview.result != nil {
                AntigravityReviewPanel(model: model, review: model.antigravityReview)
            }
            Text(L("同一模型组共用周额度和 5 小时额度。临近重置仍有富余、降到 20% 或用尽时提醒。"))
                .font(.callout).foregroundStyle(ink.secondary)
            if let snapshot = model.antigravity, model.now.timeIntervalSince(snapshot.sampledAt) <= 600 {
                ForEach(snapshot.quotas) { quota in
                    let tint: Color = quota.alertLevel == 2 ? .red : quota.alertLevel == 1 ? .orange : quota.alertLevel == 0 ? ink.accent : ink.secondary
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(quota.group).font(.headline)
                                Text(Self.windowTitle(quota)).foregroundStyle(ink.secondary)
                            }
                            Spacer()
                            Text(quota.remainingPercent.map { L("剩余 {{0}}", number($0) + "%") }
                                 ?? L(quota.disabled ? "不可用" : "尚无读数"))
                                .font(.headline.monospacedDigit()).foregroundStyle(tint)
                        }
                        if let remaining = quota.remainingPercent {
                            ProgressView(value: remaining, total: 100).tint(tint)
                                .accessibilityLabel(L("剩余 {{0}}", number(remaining) + "%"))
                        }
                        if let reset = quota.resetsAt, !quota.disabled {
                            if reset > model.now {
                                Text(L("距重置 {{0}} · {{1}} 本地时间",
                                       L(ResetTimeDisplay.remaining(until: reset, now: model.now)), L(ResetTimeDisplay.local(reset))))
                            } else {
                                Text(L("重置时间已到，等待新读数。"))
                            }
                        } else if quota.remainingPercent == 100 {
                            Text(L("当前满额，使用后再确认重置时间。")).foregroundStyle(ink.secondary)
                        }
                    }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(15).card()
                }
                Text((model.antigravityUsesCLI ? "Antigravity CLI" : "Antigravity Desktop") + " · " +
                     L("更新 {{0}}", L(ResetTimeDisplay.local(snapshot.sampledAt))))
                    .font(.caption).foregroundStyle(ink.secondary)
            } else {
                Text(L(model.antigravityLoading ? "读取中…" : model.antigravityError ?? "尚无读数"))
                    .font(.callout).foregroundStyle(ink.secondary).padding(15).card()
            }
            AntigravityNotificationStatus(controller: model.reminders)
        }
    }

    /// 翻译已知周期标签，其余保留数据源名称。
    static func windowTitle(_ quota: AntigravityQuota) -> String {
        switch quota.window {
        case "5h": L("5 小时额度")
        case "weekly", "7d": L("每周额度")
        default: quota.label
        }
    }
}

private struct AntigravityNotificationStatus: View {
    @ObservedObject var controller: ResetNotificationController
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(L("Antigravity 额度通知"), isOn: $controller.antigravityNotificationsEnabled)
            if controller.antigravityNotificationError {
                Text(L("Antigravity 系统通知未送达，请检查 macOS 通知权限。"))
                    .foregroundStyle(.orange)
            }
        }.font(.caption)
    }
}
