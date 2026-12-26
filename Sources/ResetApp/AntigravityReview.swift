import Foundation
import ResetCore
import SwiftUI

/// Only conversation metadata is listed, and only when the user opens the picker.
struct AntigravityConversation: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let modified: String

    static func parse(_ data: Data) throws -> [Self] {
        guard let output = String(data: data, encoding: .utf8),
              output.contains("STATUS"), output.contains("TITLE") else { throw AntigravityCLI.Failure.invalidOutput }
        let row = try NSRegularExpression(pattern: #"^([a-fA-F0-9-]{36})\s+\S+\s*\w*\s+(\d{4}-\d\d-\d\d \d\d:\d\d)\s+idle\s+(.+)$"#)
        return output.components(separatedBy: .newlines).compactMap { line in
            let text = line as NSString
            guard let match = row.firstMatch(in: line, range: NSRange(location: 0, length: text.length)),
                  let id = UUID(uuidString: text.substring(with: match.range(at: 1))) else { return nil }
            let title = text.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, title != "(untitled)" else { return nil }
            return Self(id: id, title: title, modified: text.substring(with: match.range(at: 2)))
        }
    }

    static func list() throws -> [Self] {
        try parse(AntigravityCLI.run(["conversations", "list", "--sort", "age", "--limit", "30"]))
    }

    static var prompt: String {
        L("仅根据这段会话已有的内容，复核尚未完成的目标，指出遗漏或矛盾，并给出下一步和验收方法。不要使用工具、读取文件、修改项目或发送消息。")
    }

    enum ReviewError: Error { case noLongerIdle, noQuota, unconfirmed }

    func review(using run: ([String], Duration) throws -> Data = { try AntigravityCLI.run($0, timeout: $1) }) throws -> String {
        let snapshot = try AntigravityQuotaSnapshot(data: run(["usage", "--json"], .seconds(20)))
        let gemini = snapshot.quotas.filter { $0.id.hasPrefix("gemini-") }
        guard gemini.contains(where: { $0.window == "5h" }),
              gemini.contains(where: { $0.window == "weekly" || $0.window == "7d" }),
              gemini.allSatisfy({ !$0.disabled && ($0.remainingPercent ?? 0) > 20 &&
                  $0.resetsAt.map { $0 > Date() } != false }) else { throw ReviewError.noQuota }
        let latest = try Self.parse(run(["conversations", "list", "--sort", "age", "--limit", "30"], .seconds(20)))
        guard latest.contains(self) else { throw ReviewError.noLongerIdle }
        try Task.checkCancellation()
        let response = try run(["--conversation", id.uuidString.lowercased(), "--model", "gemini-4-neon-high",
            "--mode", "plan", "--sandbox", "--disable-slash-commands", "--settings", #"{"useG1Credits":false}"#,
            "--print-timeout", "120s", "--output-format", "json", "--print", Self.prompt], .seconds(135))
        struct Result: Decodable {
            let conversation_id: UUID
            let status: String
            let response: String
        }
        let result = try JSONDecoder().decode(Result.self, from: response)
        guard result.conversation_id == id, result.status == "SUCCESS",
              !result.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReviewError.unconfirmed }
        return result.response
    }
}

@MainActor
final class AntigravityReview: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var sessions: [AntigravityConversation] = []
    @Published private(set) var message: String?
    @Published private(set) var result: String?
    @Published var selection: UUID?

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        selection = nil
        message = nil
        result = nil
        sessions = []
        do {
            sessions = try await Task.detached { try AntigravityConversation.list() }.value
            if sessions.isEmpty { message = L("没有可接续的空闲会话。") }
        } catch { message = L("无法列出会话，请运行 agy conversations list 检查。") }
    }

    func submit() async {
        guard !busy, let session = sessions.first(where: { $0.id == selection }) else { return }
        busy = true
        defer { busy = false }
        message = nil
        result = nil
        do {
            result = try await Task.detached { try session.review() }.value
        } catch AntigravityConversation.ReviewError.noLongerIdle {
            message = L("会话状态已变，请重新选择。")
        } catch AntigravityConversation.ReviewError.noQuota {
            message = L("Gemini 额度偏低或读数不完整，已暂停接续。")
        } catch {
            message = L("未取得复核结果。请先在原会话中检查，避免重复发送。")
        }
        sessions = []
        selection = nil
    }

    func clear() {
        guard !busy else { return }
        sessions = []
        selection = nil
        message = nil
        result = nil
    }
}

struct AntigravityReviewPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var review: AntigravityReview

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Gemini Neon · High", systemImage: "text.bubble")
                    .font(.headline)
                Spacer()
                Button(L("选择空闲会话")) { Task { await review.load() } }
                    .disabled(review.busy || !model.antigravityUsesCLI)
            }
            if review.busy {
                ProgressView().controlSize(.small)
            } else if !review.sessions.isEmpty {
                Picker(L("最近的 CLI 会话"), selection: $review.selection) {
                    Text(L("选择会话")).tag(UUID?.none)
                    ForEach(review.sessions) { session in
                        Text(session.modified + " · " + String(session.title.prefix(64))).tag(Optional(session.id))
                    }
                }
                Text(AntigravityConversation.prompt).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("发送到选中会话并复核一次")) {
                        Task {
                            await review.submit()
                            await model.refreshAntigravity()
                        }
                    }.disabled(review.selection == nil || !model.antigravityUsesCLI)
                    Button(L("取消")) { review.clear() }
                }
            }
            if let message = review.message { Text(message).foregroundStyle(.orange).font(.callout) }
            if let result = review.result {
                Text(verbatim: result).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Button(L("关闭结果")) { review.clear() }
            } else {
                Text(L("仅在确认后向原会话发送一次。使用计划模式，关闭额外 AI 点数抵扣。"))
                    .font(.caption).foregroundStyle(ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(14).card()
    }
}
