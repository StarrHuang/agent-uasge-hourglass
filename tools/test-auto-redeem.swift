import CryptoKit
import Darwin
import Foundation
import ResetCore

private enum HarnessFailure: Error, LocalizedError {
    case assertion(String)
    var errorDescription: String? {
        switch self { case let .assertion(message): message }
    }
}

private struct Scenario {
    var mode = ""
    var accountID = "acct-id"
    var scopeID = "workspace-id"
    var creditID = "opaque-credit-id"
    var expiry: Int
    var status = "available"
    var resetType = "codexRateLimits"
    var outcome = "reset"
    var availableCount: String? = "1"
    var detailKind = "complete"
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw HarnessFailure.assertion(message) }
}

private func sha256(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
}

private func accountKey(_ accountID: String = "acct-id") -> String {
    sha256("chatgpt:" + accountID)
}

private func scopeKey(_ scopeID: String = "workspace-id") -> String {
    sha256(scopeID)
}

private func setEnvironment<T>(_ values: [String: String], run: () throws -> T) rethrows -> T {
    var prior: [String: String?] = [:]
    for (key, value) in values {
        if let current = getenv(key) { prior[key] = String(cString: current) }
        else { prior.updateValue(nil, forKey: key) }
        setenv(key, value, 1)
    }
    defer {
        for (key, value) in prior {
            if let value { setenv(key, value, 1) }
            else { unsetenv(key) }
        }
    }
    return try run()
}

private func writeFakeServer(to executable: URL) throws {
    let python = #"""
#!/usr/bin/env python3
import json, os, sys

if sys.argv[1:] != ["-s", "read-only", "-a", "never", "app-server"]:
    sys.exit(9)

def send(request, result=None, error=None):
    if "id" not in request:
        return
    response = {"id": request["id"]}
    if error is not None:
        response["error"] = error
    else:
        response["result"] = result
    print(json.dumps(response, separators=(",", ":")), flush=True)

for line in sys.stdin:
    request = json.loads(line)
    with open(os.environ["FAKE_LOG"], "a", encoding="utf-8") as log:
        log.write(json.dumps(request, separators=(",", ":")) + "\n")
    method = request.get("method")
    mode = os.environ.get("FAKE_MODE", "")
    if method == "initialize":
        send(request, {})
    elif method == "account/read":
        send(request, {"account": {"type": "chatgpt", "accountId": os.environ["FAKE_ACCOUNT_ID"], "email": "private@example.test", "planType": "Plus"}})
    elif method == "account/rateLimits/read":
        expiry = int(os.environ["FAKE_EXPIRY"])
        credit = {"id": os.environ["FAKE_CREDIT_ID"], "resetType": os.environ["FAKE_RESET_TYPE"], "status": os.environ["FAKE_STATUS"], "grantedAt": expiry - 3600, "expiresAt": expiry}
        rates = {
            "accountId": os.environ["FAKE_SCOPE_ID"],
            "rateLimits": {"limit_id": "codex", "primary": {"used_percent": 30, "window_duration_mins": 300, "resets_at": expiry + 1000}},
            "rateLimitsByLimitId": {"codex": {"limit_id": "codex", "limit_name": "Codex", "primary": {"used_percent": 30, "window_duration_mins": 300, "resets_at": expiry + 1000}}},
        }
        detail_kind = os.environ.get("FAKE_DETAIL_KIND", "complete")
        if detail_kind == "complete":
            available_count = os.environ.get("FAKE_AVAILABLE_COUNT", "1")
            credit_list = [] if available_count == "0" else [credit]
            rates["rateLimitResetCredits"] = {
                "availableCount": int(available_count) if available_count.isdigit() else available_count,
                "credits": credit_list,
            }
        elif detail_kind == "missing":
            pass
        elif detail_kind == "bad-list":
            rates["rateLimitResetCredits"] = {"availableCount": 1, "credits": ["bad row"]}
        elif detail_kind == "capped":
            rates["rateLimitResetCredits"] = {"availableCount": 2, "credits": [credit]}
        send(request, rates)
    elif method == "account/rateLimitResetCredit/consume":
        if mode == "rpcFailure":
            send(request, error={"code": -32000, "message": "fixture consume failure"})
        elif mode == "badOutcome":
            send(request, {"outcome": "futureOutcome"})
        else:
            send(request, {"outcome": os.environ.get("FAKE_OUTCOME", "reset")})
    else:
        send(request, error={"code": -32601, "message": "unexpected method " + str(method)})
"""#
    try python.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
}

private func scenarioEnvironment(_ scenario: Scenario, log: URL) -> [String: String] {
    [
        "FAKE_MODE": scenario.mode,
        "FAKE_ACCOUNT_ID": scenario.accountID,
        "FAKE_SCOPE_ID": scenario.scopeID,
        "FAKE_CREDIT_ID": scenario.creditID,
        "FAKE_EXPIRY": String(scenario.expiry),
        "FAKE_STATUS": scenario.status,
        "FAKE_RESET_TYPE": scenario.resetType,
        "FAKE_OUTCOME": scenario.outcome,
        "FAKE_LOG": log.path,
        "FAKE_DETAIL_KIND": scenario.detailKind,
    ]
    .merging(scenario.availableCount.map { ["FAKE_AVAILABLE_COUNT": $0] } ?? [:]) { _, new in new }
}

private func loggedRequests(at url: URL) throws -> [[String: Any]] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let data = try Data(contentsOf: url)
    return try data.split(separator: 0x0A).map {
        guard let object = try JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] else {
            throw HarnessFailure.assertion("fake server logged a non-object request")
        }
        return object
    }
}

private func consumeRequest(in requests: [[String: Any]]) -> [String: Any]? {
    requests.first { ($0["method"] as? String) == "account/rateLimitResetCredit/consume" }
}

private func makeCard(id: String = "opaque-credit-id", expiry: Int) -> BankedResetCard {
    BankedResetCard(id: sha256(id), grantedAt: Date(timeIntervalSince1970: TimeInterval(expiry - 3600)),
                    expiresAt: Date(timeIntervalSince1970: TimeInterval(expiry)))
}

@main
private struct AutoRedeemHarness {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("fake-app-server")
        try writeFakeServer(to: executable)
        let client = CodexAppServerClient(executableURL: executable, timeout: 2)

        let now = Date().timeIntervalSince1970
        let inclusiveEdgeExpiry = Int(ceil(now)) + 599
        var eligible = Scenario(expiry: inclusiveEdgeExpiry)
        let firstLog = directory.appendingPathComponent("eligible-one.jsonl")
        let firstOutcome = try setEnvironment(scenarioEnvironment(eligible, log: firstLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: eligible.expiry))
        }
        try expect(firstOutcome == .reset, "eligible redemption maps the server outcome")
        let firstRequests = try loggedRequests(at: firstLog)
        guard let firstConsume = consumeRequest(in: firstRequests),
              let firstParams = firstConsume["params"] as? [String: Any],
              let firstKey = firstParams["idempotencyKey"] as? String,
              let firstCreditID = firstParams["creditId"] as? String else {
            throw HarnessFailure.assertion("eligible request included creditId and idempotencyKey")
        }
        try expect(firstCreditID == eligible.creditID, "the opaque backend ID is sent only after its hash matched")
        try expect(UUID(uuidString: firstKey) != nil && firstKey != eligible.creditID, "idempotency key is a UUID and hides the opaque ID")
        let initialize = firstRequests.first { ($0["method"] as? String) == "initialize" }
        let initializeParams = initialize?["params"] as? [String: Any]
        try expect(initializeParams?["capabilities"] == nil, "stable consume RPC does not opt into experimental APIs")

        eligible.outcome = "alreadyRedeemed"
        let secondLog = directory.appendingPathComponent("eligible-two.jsonl")
        let secondOutcome = try setEnvironment(scenarioEnvironment(eligible, log: secondLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: eligible.expiry))
        }
        let secondRequests = try loggedRequests(at: secondLog)
        let secondKey = (consumeRequest(in: secondRequests)?["params"] as? [String: Any])?["idempotencyKey"] as? String
        try expect(secondOutcome == .alreadyRedeemed && secondKey == firstKey,
                   "the same account, workspace, and card reuse their UUID key across process launches")

        for (raw, expected) in [("nothingToReset", CodexAppServerRedemptionOutcome.nothingToReset),
                                ("noCredit", CodexAppServerRedemptionOutcome.noCredit)] {
            var mapped = Scenario(expiry: inclusiveEdgeExpiry)
            mapped.outcome = raw
            let log = directory.appendingPathComponent("outcome-\(raw).jsonl")
            let result = try setEnvironment(scenarioEnvironment(mapped, log: log)) {
                try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: mapped.expiry))
            }
            try expect(result == expected, "server outcome \(raw) maps to its public enum case")
        }

        let overLimitExpiry = Int(ceil(Date().timeIntervalSince1970)) + 600
        let overLimit = Scenario(expiry: overLimitExpiry)
        let overLimitLog = directory.appendingPathComponent("over-limit.jsonl")
        let overLimitResult = try setEnvironment(scenarioEnvironment(overLimit, log: overLimitLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: overLimit.expiry))
        }
        try expect(overLimitResult == .unavailable && consumeRequest(in: try loggedRequests(at: overLimitLog)) == nil,
                   "remaining time greater than 600 seconds is rejected")

        let expiredExpiry = Int(Date().timeIntervalSince1970.rounded(.down)) - 1
        let expired = Scenario(expiry: expiredExpiry)
        let expiredLog = directory.appendingPathComponent("expired.jsonl")
        let expiredResult = try setEnvironment(scenarioEnvironment(expired, log: expiredLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: expired.expiry))
        }
        try expect(expiredResult == .unavailable && consumeRequest(in: try loggedRequests(at: expiredLog)) == nil,
                   "expired card is rejected at the lower boundary")

        let wrongAccount = Scenario(expiry: inclusiveEdgeExpiry)
        let wrongAccountLog = directory.appendingPathComponent("wrong-account.jsonl")
        let wrongAccountResult = try setEnvironment(scenarioEnvironment(wrongAccount, log: wrongAccountLog)) {
            try client.redeemExpiringCard(accountKey: accountKey("other-account"), scope: scopeKey(), card: makeCard(expiry: wrongAccount.expiry))
        }
        try expect(wrongAccountResult == .unavailable && consumeRequest(in: try loggedRequests(at: wrongAccountLog)) == nil,
                   "changed account identity blocks consume")

        let wrongScope = Scenario(expiry: inclusiveEdgeExpiry)
        let wrongScopeLog = directory.appendingPathComponent("wrong-scope.jsonl")
        let wrongScopeResult = try setEnvironment(scenarioEnvironment(wrongScope, log: wrongScopeLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey("other-workspace"), card: makeCard(expiry: wrongScope.expiry))
        }
        try expect(wrongScopeResult == .unavailable && consumeRequest(in: try loggedRequests(at: wrongScopeLog)) == nil,
                   "changed workspace redemption scope blocks consume")

        let wrongCard = Scenario(expiry: inclusiveEdgeExpiry)
        let wrongCardLog = directory.appendingPathComponent("wrong-card.jsonl")
        let wrongCardResult = try setEnvironment(scenarioEnvironment(wrongCard, log: wrongCardLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(),
                                          card: makeCard(id: "different-card-id", expiry: wrongCard.expiry))
        }
        try expect(wrongCardResult == .unavailable && consumeRequest(in: try loggedRequests(at: wrongCardLog)) == nil,
                   "a different hashed card ID blocks consume")

        let wrongExpiry = Scenario(expiry: inclusiveEdgeExpiry)
        let wrongExpiryLog = directory.appendingPathComponent("wrong-expiry.jsonl")
        let wrongExpiryResult = try setEnvironment(scenarioEnvironment(wrongExpiry, log: wrongExpiryLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(),
                                          card: makeCard(expiry: wrongExpiry.expiry + 2))
        }
        try expect(wrongExpiryResult == .unavailable && consumeRequest(in: try loggedRequests(at: wrongExpiryLog)) == nil,
                   "the current server expiry must match the displayed card")

        for (label, status, type) in [("redeemed", "redeemed", "codexRateLimits"),
                                      ("wrong-type", "available", "unknown")] {
            var invalidCredit = Scenario(expiry: inclusiveEdgeExpiry)
            invalidCredit.status = status
            invalidCredit.resetType = type
            let log = directory.appendingPathComponent("\(label).jsonl")
            let result = try setEnvironment(scenarioEnvironment(invalidCredit, log: log)) {
                try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: invalidCredit.expiry))
            }
            try expect(result == .unavailable && consumeRequest(in: try loggedRequests(at: log)) == nil,
                       "credit with \(label) metadata is rejected")
        }

        for (label, availableCount, detailKind) in [("zero-count", Optional("0"), "complete"),
                                                      ("invalid-count", Optional("invalid"), "complete"),
                                                      ("missing-details", Optional("1"), "missing"),
                                                      ("bad-details", Optional("1"), "bad-list")] {
            var incomplete = Scenario(expiry: inclusiveEdgeExpiry)
            incomplete.availableCount = availableCount
            incomplete.detailKind = detailKind
            let log = directory.appendingPathComponent("\(label).jsonl")
            let result = try setEnvironment(scenarioEnvironment(incomplete, log: log)) {
                try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: incomplete.expiry))
            }
            try expect(result == .unavailable && consumeRequest(in: try loggedRequests(at: log)) == nil,
                       "\(label) cannot authorize consume")
        }

        var cappedWithTarget = Scenario(expiry: inclusiveEdgeExpiry)
        cappedWithTarget.availableCount = "2"
        cappedWithTarget.detailKind = "capped"
        let cappedLog = directory.appendingPathComponent("capped-with-target.jsonl")
        let cappedResult = try setEnvironment(scenarioEnvironment(cappedWithTarget, log: cappedLog)) {
            try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(),
                                          card: makeCard(expiry: cappedWithTarget.expiry))
        }
        try expect(cappedResult == .reset && consumeRequest(in: try loggedRequests(at: cappedLog)) != nil,
                   "a capped detail list can authorize when the exact matching available card is present")

        var rpcFailure = Scenario(expiry: inclusiveEdgeExpiry)
        rpcFailure.mode = "rpcFailure"
        let rpcLog = directory.appendingPathComponent("rpc-failure.jsonl")
        do {
            _ = try setEnvironment(scenarioEnvironment(rpcFailure, log: rpcLog)) {
                try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: rpcFailure.expiry))
            }
            throw HarnessFailure.assertion("RPC rejection is surfaced")
        } catch CodexAppServerError.rpc {
            try expect(consumeRequest(in: try loggedRequests(at: rpcLog)) != nil, "RPC error followed a single consume attempt")
        }

        var badOutcome = Scenario(expiry: inclusiveEdgeExpiry)
        badOutcome.mode = "badOutcome"
        let badOutcomeLog = directory.appendingPathComponent("bad-outcome.jsonl")
        do {
            _ = try setEnvironment(scenarioEnvironment(badOutcome, log: badOutcomeLog)) {
                try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: badOutcome.expiry))
            }
            throw HarnessFailure.assertion("unknown server outcome is rejected")
        } catch CodexAppServerError.malformedResponse {
            // Expected: only protocol-defined outcomes are accepted.
        }

        let canceled = Scenario(expiry: inclusiveEdgeExpiry)
        let canceledLog = directory.appendingPathComponent("canceled.jsonl")
        let canceledTask = Task<Bool, Never> {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try setEnvironment(scenarioEnvironment(canceled, log: canceledLog)) {
                    try client.redeemExpiringCard(accountKey: accountKey(), scope: scopeKey(), card: makeCard(expiry: canceled.expiry))
                }
                return false
            } catch is CancellationError {
                return true
            } catch {
                return false
            }
        }
        let cancellationStopped = await canceledTask.value
        try expect(cancellationStopped, "cancellation stops immediately before the mutation")
        try expect(consumeRequest(in: try loggedRequests(at: canceledLog)) == nil, "canceled attempt never sent consume")

        var read = Scenario(expiry: inclusiveEdgeExpiry)
        read.availableCount = "1"
        let usageLog = directory.appendingPathComponent("usage.jsonl")
        let usage = try setEnvironment(scenarioEnvironment(read, log: usageLog)) {
            try client.fetchAccountUsage(sampledAt: Date(timeIntervalSince1970: TimeInterval(inclusiveEdgeExpiry - 1000)))
        }
        try expect(usage.snapshot.accountKey == accountKey(), "usage read preserves stable account identity")
        try expect(usage.redemptionScope == scopeKey(), "workspace account ID is hashed into a separate scope")
        try expect(usage.banked?.cards.map(\.id) == [sha256(read.creditID)], "detailed reset card ID is hashed")

        read.availableCount = "2"
        read.detailKind = "capped"
        let partialLog = directory.appendingPathComponent("partial-usage.jsonl")
        let partial = try setEnvironment(scenarioEnvironment(read, log: partialLog)) {
            try client.fetchAccountUsage()
        }
        try expect(partial.snapshot.windows.count == 1 && partial.banked == nil,
                   "incomplete optional credit details do not fail quota reads and trigger the caller fallback")

        read.detailKind = "bad-list"
        read.availableCount = "1"
        let malformedLog = directory.appendingPathComponent("malformed-usage.jsonl")
        let malformed = try setEnvironment(scenarioEnvironment(read, log: malformedLog)) {
            try client.fetchAccountUsage()
        }
        try expect(malformed.snapshot.windows.count == 1 && malformed.banked == nil,
                   "malformed optional credit details do not break ordinary usage reads")

        print("PASS: guarded consume transport, identity scope, fresh credit eligibility, RPC outcomes, idempotency, and fake-server boundaries")
    }
}
