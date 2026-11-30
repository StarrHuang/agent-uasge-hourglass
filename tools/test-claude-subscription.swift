import Foundation
import ResetCore

@main
struct ClaudeSubscriptionChecks {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let sessionID = "c2c85fd9-3847-4ba7-942b-81d8bf69996a"
        let fixture: [String: Any] = [
            "session_id": sessionID,
            "transcript_path": "/private/path/that-must-not-be-cached.jsonl",
            "cost": ["total_api_duration_ms": 9876.5],
            "rate_limits": [
                "five_hour": ["used_percentage": 37.5, "resets_at": now.timeIntervalSince1970 + 1800],
                "seven_day": ["used_percentage": 81.2, "resets_at": now.timeIntervalSince1970 + 86400],
            ],
        ]
        let input = try JSONSerialization.data(withJSONObject: fixture)
        let reading = try ClaudeSubscriptionClient.snapshot(fromStatusLine: input, sampledAt: now)
        precondition(reading.snapshot.sampledAt == now)
        precondition(reading.snapshot.quotas.count == 2)
        precondition(reading.snapshot.quotas[0].id == "claude-5h")
        precondition(reading.snapshot.quotas[0].remainingPercent == 62.5)
        precondition(reading.snapshot.quotas[0].resetsAt == now.addingTimeInterval(1800))
        precondition(abs((reading.snapshot.quotas[1].remainingPercent ?? 0) - 18.8) < 0.000001)
        precondition(reading.accountKey?.hasPrefix("claude-session:") == true)
        precondition(reading.accountKey?.contains(sessionID) == false)
        precondition(reading.scope == .session)

        let shared = try ClaudeSubscriptionClient.snapshot(fromStatusLine: input, sampledAt: now,
                                                             profile: "  one Claude subscription  ")
        precondition(shared.scope == .sharedProfile)
        precondition(shared.accountKey?.hasPrefix("claude-profile:") == true)
        precondition(shared.accountKey?.contains("one Claude subscription") == false)
        let otherProfile = try ClaudeSubscriptionClient.snapshot(fromStatusLine: input, sampledAt: now,
                                                                  profile: "another subscription")
        precondition(shared.accountKey != otherProfile.accountKey)

        let sanitized = try ClaudeSubscriptionClient.sanitizedSampleData(fromStatusLine: input, sampledAt: now)
        let sanitizedText = String(decoding: sanitized, as: UTF8.self)
        precondition(!sanitizedText.contains(sessionID))
        precondition(!sanitizedText.contains("transcript_path"))
        precondition(!sanitizedText.contains("private/path"))
        let fresh = try ClaudeSubscriptionClient.reading(fromCacheData: sanitized, now: now.addingTimeInterval(600))
        precondition(fresh.snapshot.quotas.count == 2)
        do {
            _ = try ClaudeSubscriptionClient.reading(fromCacheData: sanitized, now: now.addingTimeInterval(601))
            preconditionFailure("a cached sample older than ten minutes was accepted")
        } catch ClaudeSubscriptionClient.Failure.staleSample { }
        let shortResetFixture: [String: Any] = ["rate_limits": [
            "five_hour": ["used_percentage": 50, "resets_at": now.timeIntervalSince1970 + 100],
            "seven_day": ["used_percentage": 25, "resets_at": now.timeIntervalSince1970 + 100],
        ]]
        let shortResetInput = try JSONSerialization.data(withJSONObject: shortResetFixture)
        let shortResetCache = try ClaudeSubscriptionClient.sanitizedSampleData(fromStatusLine: shortResetInput, sampledAt: now)
        do {
            _ = try ClaudeSubscriptionClient.reading(fromCacheData: shortResetCache, now: now.addingTimeInterval(101))
            preconditionFailure("a cache with reset windows in the past was accepted")
        } catch ClaudeSubscriptionClient.Failure.expiredSample { }

        let partial: [String: Any] = [
            "session_id": sessionID,
            "rate_limits": [
                "five_hour": ["used_percentage": 12.0, "resets_at": now.timeIntervalSince1970 + 100],
                "seven_day": ["used_percentage": 20.0, "resets_at": now.timeIntervalSince1970 - 1],
            ],
        ]
        let partialInput = try JSONSerialization.data(withJSONObject: partial)
        let partialReading = try ClaudeSubscriptionClient.snapshot(fromStatusLine: partialInput, sampledAt: now)
        precondition(partialReading.snapshot.quotas.count == 1)
        precondition(partialReading.snapshot.quotas[0].window == "5h")

        let malformed = try JSONSerialization.data(withJSONObject: ["rate_limits": [
            "five_hour": ["used_percentage": 1000],
            "seven_day": ["used_percentage": -1],
        ]])
        do {
            _ = try ClaudeSubscriptionClient.snapshot(fromStatusLine: malformed, sampledAt: now)
            preconditionFailure("invalid rate-limit percentages were accepted")
        } catch ClaudeSubscriptionClient.Failure.invalidStatusLine { }

        try cacheInvalidationCheck(valid: input, sessionID: sessionID)
        try bridgeSetupCheck(input: input)
        try legacyBridgeMigrationCheck(input: input)

        print("PASS: Claude status-line parsing, legacy wrapper migration, custom command preservation, and renamed app capture")
    }

    private static func cacheInvalidationCheck(valid input: Data, sessionID: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude cache fixture \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheURL = root.appendingPathComponent("nested/latest.json")
        try ClaudeSubscriptionClient.captureStatusLineInput(input, cacheURL: cacheURL, profile: "subscription A")
        let initial = try ClaudeSubscriptionClient.reading(fromCacheData: Data(contentsOf: cacheURL), now: .now)
        precondition(initial.scope == .sharedProfile)
        let fileMode = (try FileManager.default.attributesOfItem(atPath: cacheURL.path)[.posixPermissions] as? NSNumber)?.intValue
        let directoryMode = (try FileManager.default.attributesOfItem(atPath: cacheURL.deletingLastPathComponent().path)[.posixPermissions] as? NSNumber)?.intValue
        precondition(fileMode == 0o600 && directoryMode == 0o700)

        let noRates = try JSONSerialization.data(withJSONObject: ["session_id": sessionID, "other": "ignored"])
        do {
            try ClaudeSubscriptionClient.captureStatusLineInput(noRates, cacheURL: cacheURL, profile: "subscription A")
            preconditionFailure("status-line input without rates was accepted")
        } catch ClaudeSubscriptionClient.Failure.invalidStatusLine { }
        do {
            _ = try ClaudeSubscriptionClient.reading(fromCacheData: Data(contentsOf: cacheURL), now: .now)
            preconditionFailure("old quota windows remained visible after a no-rates status-line payload")
        } catch ClaudeSubscriptionClient.Failure.invalidStatusLine { }
    }

    private static func bridgeSetupCheck(input: Data) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude bridge fixture \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let settingsURL = root.appendingPathComponent("config/settings.json")
        let support = root.appendingPathComponent("support", isDirectory: true)
        let oldApp = root.appendingPathComponent("Codex Jet.app/Contents/MacOS/CodexReset")
        let newApp = root.appendingPathComponent("Agent uasge Hourglass.app/Contents/MacOS/CodexReset")
        let marker = root.appendingPathComponent("bridge-capture-called")
        try FileManager.default.createDirectory(at: oldApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: newApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\ncat >/dev/null\n".write(to: oldApp, atomically: true, encoding: .utf8)
        try "#!/bin/sh\nif [ \"$1\" = \"--claude-statusline-capture\" ]; then cat >/dev/null; printf called > \"$AGENT_HOURGLASS_TEST_MARKER\"; fi\n".write(to: newApp, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: oldApp.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: newApp.path)
        let settings: [String: Any] = [
            "unrelated": ["preserved": true],
            "statusLine": ["type": "command", "command": "cat", "padding": 2, "refreshInterval": 123],
        ]
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]).write(to: settingsURL)

        try ClaudeSubscriptionClient.enableBridge(settingsURL: settingsURL, appExecutableURL: oldApp, supportDirectory: support)
        let configuredData = try Data(contentsOf: settingsURL)
        let configured = try JSONSerialization.jsonObject(with: configuredData) as! [String: Any]
        let line = configured["statusLine"] as! [String: Any]
        let command = line["command"] as! String
        precondition(line["type"] as? String == "command")
        precondition(line["padding"] as? Int == 2 && line["refreshInterval"] as? Int == 123)
        precondition((configured["unrelated"] as? [String: Any])?["preserved"] as? Bool == true)
        precondition(!command.contains("cat"))

        let backupDirectory = support.appendingPathComponent("backups", isDirectory: true)
        let backups = try FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)
        precondition(backups.count == 1)
        let backupText = try String(contentsOf: backups[0], encoding: .utf8)
        precondition(backupText.contains("\"command\":\"cat\""))
        let backupMode = (try FileManager.default.attributesOfItem(atPath: backups[0].path)[.posixPermissions] as? NSNumber)?.intValue
        precondition(backupMode == 0o600)

        try ClaudeSubscriptionClient.enableBridge(settingsURL: settingsURL, appExecutableURL: oldApp, supportDirectory: support)
        let repeatedSetupData = try Data(contentsOf: settingsURL)
        let repeatedBackups = try FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)
        precondition(repeatedSetupData == configuredData)
        precondition(repeatedBackups.count == 1)

        try FileManager.default.removeItem(at: oldApp)
        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["AGENT_HOURGLASS_TEST_MARKER"] = marker.path
        process.environment = environment
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: input)
        try stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0)
        precondition(output == input, "the previous statusLine command's stdout was not preserved")
        let markerText = try String(contentsOf: marker, encoding: .utf8)
        precondition(markerText == "called", "the stale absolute app path did not resolve to the renamed app")
    }

    private static func legacyBridgeMigrationCheck(input: Data) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude v0.22 bridge migration \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let oldApp = root.appendingPathComponent("Codex Jet.app/Contents/MacOS/CodexReset")
        let newApp = root.appendingPathComponent("Agent uasge Hourglass.app/Contents/MacOS/CodexReset")
        let support = root.appendingPathComponent("support", isDirectory: true)
        let wrapperURL = support.appendingPathComponent("statusline-bridge.py")
        let settingsURL = root.appendingPathComponent("config/settings.json")
        let backupURL = support.appendingPathComponent("backups/settings-v0.22.json")
        let marker = root.appendingPathComponent("legacy-bridge-capture-called")
        try FileManager.default.createDirectory(at: oldApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: newApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\ncat >/dev/null\n".write(to: oldApp, atomically: true, encoding: .utf8)
        try "#!/bin/sh\nif [ \"$1\" = \"--claude-statusline-capture\" ]; then cat >/dev/null; printf called > \"$AGENT_HOURGLASS_TEST_MARKER\"; fi\n".write(to: newApp, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: oldApp.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: newApp.path)

        let wrapperV022 = #"""
#!/usr/bin/python3
import json
import os
import subprocess
import sys

app, backup = sys.argv[1], sys.argv[2]
payload = sys.stdin.buffer.read()
try:
    subprocess.run([app, "--claude-statusline-capture"], input=payload,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
except Exception:
    pass
try:
    with open(backup, "r", encoding="utf-8") as f:
        settings = json.load(f)
    original = settings.get("statusLine", {}).get("command")
    if isinstance(original, str) and original:
        shell = os.environ.get("SHELL") or "/bin/zsh"
        result = subprocess.run([shell, "-c", original], input=payload, check=False)
        raise SystemExit(result.returncode)
except SystemExit:
    raise
except Exception:
    raise SystemExit(1)
"""#
        try wrapperV022.write(to: wrapperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapperURL.path)
        let configuredCommand = "/usr/bin/python3 '\(wrapperURL.path)' '\(oldApp.path)' '\(backupURL.path)'"
        let settingsObject: [String: Any] = [
            "unrelated": ["preserved": true],
            "statusLine": ["type": "command", "command": configuredCommand, "padding": 2, "refreshInterval": 123],
        ]
        let settingsData = try JSONSerialization.data(withJSONObject: settingsObject, options: [.sortedKeys])
        let backupData = try JSONSerialization.data(withJSONObject: [
            "statusLine": ["type": "command", "command": "cat", "padding": 2, "refreshInterval": 123],
        ], options: [.sortedKeys])
        try settingsData.write(to: settingsURL)
        try backupData.write(to: backupURL)
        let originalWrapperMode = (try FileManager.default.attributesOfItem(atPath: wrapperURL.path)[.posixPermissions] as? NSNumber)?.intValue

        try ClaudeSubscriptionClient.migrateOwnedBridgeWrapper(at: wrapperURL)
        let settingsAfterMigration = try Data(contentsOf: settingsURL)
        let backupAfterMigration = try Data(contentsOf: backupURL)
        let wrapperAfterMigration = try String(contentsOf: wrapperURL, encoding: .utf8)
        precondition(settingsAfterMigration == settingsData)
        precondition(backupAfterMigration == backupData)
        precondition(wrapperAfterMigration != wrapperV022)
        let migratedWrapperMode = (try FileManager.default.attributesOfItem(atPath: wrapperURL.path)[.posixPermissions] as? NSNumber)?.intValue
        precondition(originalWrapperMode == migratedWrapperMode && migratedWrapperMode == 0o700)

        let customWrapperURL = support.appendingPathComponent("custom-bridge.py")
        let customWrapper = Data("# user-customized wrapper\n".utf8)
        try customWrapper.write(to: customWrapperURL)
        try ClaudeSubscriptionClient.migrateOwnedBridgeWrapper(at: customWrapperURL)
        let customWrapperAfterMigration = try Data(contentsOf: customWrapperURL)
        precondition(customWrapperAfterMigration == customWrapper)

        try FileManager.default.removeItem(at: oldApp)
        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", configuredCommand]
        process.standardInput = stdin
        process.standardOutput = stdout
        let stderr = Pipe()
        process.standardError = stderr
        var environment = ProcessInfo.processInfo.environment
        environment["AGENT_HOURGLASS_TEST_MARKER"] = marker.path
        process.environment = environment
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: input)
        try stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let errorText = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if process.terminationStatus != 0 {
            FileHandle.standardError.write(Data("Legacy bridge failed: \(errorText)\n".utf8))
        }
        precondition(process.terminationStatus == 0)
        precondition(output == input, "migration did not preserve the custom statusLine command output")
        let markerText = try String(contentsOf: marker, encoding: .utf8)
        precondition(markerText == "called", "the v0.22 wrapper migration did not invoke the renamed app")
        let finalSettings = try Data(contentsOf: settingsURL)
        precondition(finalSettings == settingsData, "migration rewrote Claude Code settings")
    }
}
