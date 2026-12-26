import Foundation
import ResetCore
@testable import ResetApp

@main
struct GeminiChecks {
    static func main() throws {
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let iso = ISO8601DateFormatter()
        func usage(_ weekly: Double = 0.9, _ short: Double = 1, hours: Double = 36,
                   shortHours: Double = 5, status: String = "SUCCESS") throws -> Data {
            let windows: [[String: Any]] = [
                ["id": "gemini-weekly", "window": "weekly", "remaining_fraction": weekly,
                 "reset_time": iso.string(from: now.addingTimeInterval(hours * 3600))],
                ["id": "gemini-5h", "window": "5h", "remaining_fraction": short,
                 "reset_time": iso.string(from: now.addingTimeInterval(shortHours * 3600))]
            ]
            return try JSONSerialization.data(withJSONObject: [
                "status": status, "command": ["name": "usage", "data": [
                    "groups": [["name": "Gemini Models", "buckets": windows]]
                ]]
            ])
        }
        let data = try usage()
        let snapshot = try AntigravityQuotaSnapshot(data: data, sampledAt: now)
        precondition(snapshot.quotas.count == 2 && snapshot.quotas[0].remainingPercent == 90)
        precondition(snapshot.quotas[1].resetsAt == nil, "Full, sliding five-hour readings are not real deadlines")
        let opportunity = GeminiOpportunity.evaluate(snapshot: snapshot, rows: [], now: now)
        precondition(opportunity?.window == "weekly" && opportunity?.projected == nil)
        precondition(opportunity?.targetPerHour == 2.5)
        precondition(GeminiOpportunity.evaluate(snapshot: snapshot, rows: [], now: now.addingTimeInterval(601)) == nil)
        for raw in try [usage(1, 0), usage(1, 0.2), usage(1.5, 0.6), usage(1, 1, hours: 49),
                        usage(1, 1, hours: 0), usage(0.49, 1)] {
            let reading = try AntigravityQuotaSnapshot(data: raw, sampledAt: now)
            precondition(GeminiOpportunity.evaluate(snapshot: reading, rows: [], now: now) == nil)
        }
        func forecast(_ index: Int, _ status: UsageRhythmProjection.DeadlineStatus, _ remaining: Double) -> SubscriptionRow {
            let quota = snapshot.quotas[index]
            let point = UsageRhythmPoint(sampledAt: now, remainingPercent: quota.remainingPercent!, resetsAt: quota.resetsAt)
            let estimate = UsageRhythmProjection(
                state: .sufficient, deadlineStatus: status, currentRemainingPercent: quota.remainingPercent,
                expectedBurnPercent: nil, remainingAtDeadlinePercent: remaining, deficitPercent: nil,
                estimatedExhaustionAt: nil, hoursUntilDeadline: 36, coverageRatio: 1,
                observedHistoryHours: 24, observedSpanHours: 72, hourlyProfiles: [])
            return .init(provider: "Antigravity", key: .init(provider: "Antigravity", account: "preview", window: quota.id),
                         label: quota.label, point: point, forecast: estimate)
        }
        let surplus = forecast(0, .enough, 35)
        precondition(GeminiOpportunity.evaluate(snapshot: snapshot, rows: [surplus], now: now)?.projected == 35)
        precondition(GeminiOpportunity.evaluate(snapshot: snapshot, rows: [forecast(0, .enough, 14)], now: now) == nil)
        precondition(GeminiOpportunity.evaluate(snapshot: snapshot, rows: [surplus, forecast(1, .short, 0)], now: now) == nil)
        let imminent = try AntigravityQuotaSnapshot(data: usage(0.8, 0.65, shortHours: 1), sampledAt: now)
        precondition(GeminiOpportunity.evaluate(snapshot: imminent, rows: [], now: now)?.window == "5h")
        let missing = AntigravityQuotaSnapshot(sampledAt: now, quotas: [snapshot.quotas[0]])
        precondition(GeminiOpportunity.evaluate(snapshot: missing, rows: [], now: now) == nil)
        do {
            _ = try AntigravityQuotaSnapshot(data: usage(status: "FAILED"))
            fatalError("A failed usage command must not produce a reading")
        } catch AntigravityQuotaError.noWindows {}
        let id = UUID(), busyID = UUID()
        let header = "ID                                    SIZE      MODIFIED          STATUS  TITLE\n"
        let rows = header + """
        \(id.uuidString)  10.2 KB   2026-03-01 08:00  idle    Test dialogue
        \(busyID.uuidString)  11.0 KB   2026-03-01 08:01  running    Another dialogue
        \(UUID().uuidString)  1.1 KB   2026-03-01 08:02  idle    (untitled)
        """
        let sessions = try AntigravityConversation.parse(Data(rows.utf8))
        precondition(sessions.count == 1 && sessions[0].id == id)
        let session = sessions[0]
        var sends = 0
        let reply = try session.review { args, _ in
            if args.first == "usage" { return data }
            if args.first == "conversations" { return Data(rows.utf8) }
            sends += 1
            precondition(args[0...1] == ["--conversation", id.uuidString.lowercased()])
            precondition(args.contains("--sandbox") && args.contains("--disable-slash-commands"))
            precondition(args.contains("plan") && args.contains(#"{"useG1Credits":false}"#))
            precondition(args.last == AntigravityConversation.prompt && !args.contains(session.title))
            return try JSONSerialization.data(withJSONObject: ["conversation_id": id.uuidString,
                                                                "status": "SUCCESS", "response": "review"])
        }
        precondition(reply == "review" && sends == 1)
        do {
            _ = try session.review { args, _ in
                if args.first == "usage" { return data }
                precondition(args.first == "conversations", "Busy conversation must not receive a prompt")
                return Data(header.utf8)
            }
            fatalError("Conversation changed")
        } catch AntigravityConversation.ReviewError.noLongerIdle {}
        do {
            _ = try session.review { args, _ in
                precondition(args.first == "usage")
                return try usage(1, 0.2)
            }
            fatalError("Quota too low")
        } catch AntigravityConversation.ReviewError.noQuota {}
        do {
            _ = try session.review { args, _ in
                if args.first == "usage" { return data }
                if args.first == "conversations" { return Data(rows.utf8) }
                return try JSONSerialization.data(withJSONObject: ["conversation_id": busyID.uuidString,
                                                                    "status": "SUCCESS", "response": "review"])
            }
            fatalError("Response to another session must not appear here")
        } catch AntigravityConversation.ReviewError.unconfirmed {}
        print("PASS: CLI windows, sliding deadlines, shared quota guards and a single scoped, confirmed review")
    }
}
