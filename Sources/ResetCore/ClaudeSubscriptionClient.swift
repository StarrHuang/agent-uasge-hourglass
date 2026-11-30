import CryptoKit
import CoreFoundation
import Foundation

/// Reads quota values supplied by Claude Code's documented status-line JSON.
/// The status-line hook is opt-in; `enableBridge()` preserves and composes an
/// existing statusLine command instead of replacing it.
public struct ClaudeSubscriptionClient {
    public enum Failure: LocalizedError {
        case noSample
        case staleSample
        case expiredSample
        case invalidStatusLine
        case settingsChanged
        case malformedSettings
        case unsupportedStatusLine

        public var errorDescription: String? {
            switch self {
            case .noSample:
                return "Claude Code has not provided a status-line quota sample yet. Start or resume a Claude Code session after enabling the bridge."
            case .staleSample:
                return "The latest Claude Code quota sample is older than 10 minutes. Resume an active Claude Code session to refresh it."
            case .expiredSample:
                return "Claude Code's cached subscription windows have passed their reset times. Resume an active Claude Code session to refresh them."
            case .invalidStatusLine:
                return "Claude Code's status-line input did not contain any valid subscription rate-limit reading."
            case .settingsChanged:
                return "Claude Code settings changed during bridge setup. No settings were overwritten; retry setup."
            case .malformedSettings:
                return "Claude Code settings could not be read as a JSON object."
            case .unsupportedStatusLine:
                return "The existing Claude Code statusLine uses a format this bridge cannot safely compose. Keep the current command and add the documented capture call manually."
            }
        }
    }

    public struct Reading: Sendable {
        public enum Scope: Sendable { case sharedProfile, session, unavailable }
        public let snapshot: AntigravityQuotaSnapshot
        /// A one-way hash of Claude Code's documented `session_id`, not an account ID.
        /// It isolates local history by session when account identity is unavailable.
        public let accountKey: String?
        public var scopeKey: String? { accountKey }
        public var scope: Scope {
            guard let accountKey else { return .unavailable }
            return accountKey.hasPrefix("claude-profile:") ? .sharedProfile : .session
        }
    }

    private struct CachedQuota: Codable, Equatable {
        let id: String
        let group: String
        let label: String
        let window: String
        let remainingPercent: Double
        let resetsAt: Date?
    }

    private struct CachedSample: Codable {
        let sampledAt: Date
        let scopeKey: String?
        let totalAPIDurationMs: Double?
        let quotas: [CachedQuota]
    }

    private static let group = "Claude Code Subscription"
    private static let sampleMaxAge: TimeInterval = 600

    public init() {}

    /// Returns only a recent sample captured from Claude Code's status-line hook.
    public func fetch() async throws -> Reading {
        let url = Self.sampleURL
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch {
            let cocoa = error as NSError
            if cocoa.domain == NSCocoaErrorDomain, cocoa.code == NSFileReadNoSuchFileError { throw Failure.noSample }
            throw error
        }
        return try Self.reading(fromCacheData: data, now: .now)
    }

    /// Applies the same age gate as `fetch()` to an isolated fixture or cache read.
    public static func reading(fromCacheData data: Data, now: Date) throws -> Reading {
        let cached = try JSONDecoder().decode(CachedSample.self, from: data)
        let age = now.timeIntervalSince(cached.sampledAt)
        guard age >= 0, age <= sampleMaxAge else { throw Failure.staleSample }
        guard !cached.quotas.isEmpty else { throw Failure.invalidStatusLine }
        let quotas = cached.quotas.filter { $0.resetsAt.map { $0 > now } ?? true }.map {
            AntigravityQuota(id: $0.id, group: $0.group, label: $0.label, window: $0.window,
                             remainingPercent: $0.remainingPercent, resetsAt: $0.resetsAt, disabled: false)
        }
        guard !quotas.isEmpty else { throw Failure.expiredSample }
        return Reading(snapshot: AntigravityQuotaSnapshot(sampledAt: cached.sampledAt, quotas: quotas),
                       accountKey: cached.scopeKey)
    }

    /// Called by the app's `--claude-statusline-capture` entry point. It ignores
    /// every input field except documented rate limits and session ID, and stores
    /// only quota percentages, reset dates, timestamp, and a scope hash.
    public static func captureStatusLineInput(_ data: Data) throws {
        try captureStatusLineInput(data, cacheURL: sampleURL, profile: sharedProfileFromEnvironment())
    }

    /// Injection point for safe tests; production capture uses the fixed app-support cache.
    public static func captureStatusLineInput(_ data: Data, cacheURL: URL, profile: String? = nil) throws {
        let sample: CachedSample
        do {
            sample = try parseStatusLine(data, sampledAt: .now, profile: profile)
        } catch Failure.invalidStatusLine {
            try writeCache(CachedSample(sampledAt: .now, scopeKey: nil, totalAPIDurationMs: nil, quotas: []), at: cacheURL)
            throw Failure.invalidStatusLine
        }
        try writeCache(sample, at: cacheURL)
    }

    private static func writeCache(_ sample: CachedSample, at cacheURL: URL) throws {
        let directory = cacheURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        if FileManager.default.fileExists(atPath: cacheURL.path) {
            let currentData = try Data(contentsOf: cacheURL)
            let current = try JSONDecoder().decode(CachedSample.self, from: currentData)
            if current.scopeKey == sample.scopeKey,
               current.totalAPIDurationMs == sample.totalAPIDurationMs,
               current.quotas == sample.quotas { return }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(sample).write(to: cacheURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path)
    }

    /// Encodes only quota fields, capture time, and a session-scoped hash.
    public static func sanitizedSampleData(fromStatusLine data: Data, sampledAt: Date = .now,
                                           profile: String? = nil) throws -> Data {
        let sample = try parseStatusLine(data, sampledAt: sampledAt, profile: profile)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(sample)
    }

    /// Parses a documented status-line payload without reading or writing local account data.
    public static func snapshot(fromStatusLine data: Data, sampledAt: Date = .now,
                                profile: String? = nil) throws -> Reading {
        let sample = try parseStatusLine(data, sampledAt: sampledAt, profile: profile)
        let quotas = sample.quotas.map {
            AntigravityQuota(id: $0.id, group: $0.group, label: $0.label, window: $0.window,
                             remainingPercent: $0.remainingPercent, resetsAt: $0.resetsAt, disabled: false)
        }
        return Reading(snapshot: AntigravityQuotaSnapshot(sampledAt: sample.sampledAt, quotas: quotas),
                       accountKey: sample.scopeKey)
    }

    /// Adds an opt-in status-line hook. Existing status-line content is retained,
    /// its original command is backed up with the original settings, and a small
    /// wrapper feeds the same stdin bytes to the capture mode and existing command.
    public static func enableBridge() throws {
        let environment = ProcessInfo.processInfo.environment
        let configDirectory = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
        guard let executableURL = Bundle.main.executableURL else { throw Failure.unsupportedStatusLine }
        try enableBridge(settingsURL: configDirectory.appendingPathComponent("settings.json"),
                         appExecutableURL: executableURL,
                         supportDirectory: FileManager.default.homeDirectoryForCurrentUser
                            .appendingPathComponent("Library/Application Support/CodexReset/ClaudeStatusLine", isDirectory: true))
    }

    /// Repairs only the exact status-line wrapper shipped in v0.22.0. Claude's
    /// settings and the backed-up custom command are never rewritten.
    public static func migrateOwnedBridgeWrapper() throws {
        let supportDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodexReset/ClaudeStatusLine", isDirectory: true)
        try migrateOwnedBridgeWrapper(at: supportDirectory.appendingPathComponent("statusline-bridge.py"))
    }

    /// Injection point for isolated tests of the first-launch wrapper migration.
    public static func migrateOwnedBridgeWrapper(at wrapperURL: URL) throws {
        guard FileManager.default.fileExists(atPath: wrapperURL.path) else { return }
        let bytes = try Data(contentsOf: wrapperURL)
        guard bytes == Data(Self.legacyV022WrapperSource.utf8) else { return }
        try Data(Self.wrapperSource.utf8).write(to: wrapperURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapperURL.path)
        guard try Data(contentsOf: wrapperURL) == Data(Self.wrapperSource.utf8) else {
            throw Failure.settingsChanged
        }
    }

    /// Dependency-injected setup entry point, also used for isolated setup tests.
    public static func enableBridge(settingsURL: URL, appExecutableURL: URL, supportDirectory: URL) throws {
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let originalData = try readSettingsData(at: settingsURL)
        var settings = try decodeSettings(originalData)
        var statusLine = settings["statusLine"] as? [String: Any] ?? [:]
        if settings["statusLine"] != nil, settings["statusLine"] as? [String: Any] == nil {
            throw Failure.unsupportedStatusLine
        }

        let previousCommand: String?
        if let type = statusLine["type"] as? String, type != "command" {
            throw Failure.unsupportedStatusLine
        } else if let command = statusLine["command"] {
            guard let string = command as? String, !string.isEmpty else { throw Failure.unsupportedStatusLine }
            previousCommand = string
        } else {
            previousCommand = nil
        }

        let wrapperURL = supportDirectory.appendingPathComponent("statusline-bridge.py")
        try migrateOwnedBridgeWrapper(at: wrapperURL)
        if let previousCommand, previousCommand.contains(wrapperURL.path) {
            guard let existing = try? String(contentsOf: wrapperURL, encoding: .utf8), existing == wrapperSource else {
                throw Failure.unsupportedStatusLine
            }
            return
        }

        let backups = supportDirectory.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: supportDirectory.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
        let stamp = ISO8601DateFormatter().string(from: Date.now).replacingOccurrences(of: ":", with: "-")
        let backupURL = backups.appendingPathComponent("settings-\(stamp)-\(UUID().uuidString.lowercased()).json")
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { throw Failure.settingsChanged }
        try originalData.write(to: backupURL, options: .atomic)
        let originalPermissions = try settingsPermissions(settingsURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)

        let wrapper = Self.wrapperSource
        try wrapper.write(to: wrapperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapperURL.path)

        // The wrapper reads the old command from a protected exact settings backup.
        // Claude's command is never logged or interpolated into executable shell text.
        statusLine["type"] = "command"
        statusLine["command"] = "/usr/bin/python3 \(Self.shellQuote(wrapperURL.path)) \(Self.shellQuote(appExecutableURL.path)) \(Self.shellQuote(backupURL.path))"
        if statusLine["refreshInterval"] == nil { statusLine["refreshInterval"] = 300 }
        settings["statusLine"] = statusLine

        guard try readSettingsData(at: settingsURL) == originalData else { throw Failure.settingsChanged }
        let newCommand = statusLine["command"] as! String
        let encoded = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
        try encoded.write(to: settingsURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: originalPermissions], ofItemAtPath: settingsURL.path)
        let writtenSettings = try decodeSettings(readSettingsData(at: settingsURL))
        let writtenCommand = ((writtenSettings["statusLine"] as? [String: Any])?["command"] as? String)
        let writtenPermissions = try settingsPermissions(settingsURL)
        guard writtenCommand == newCommand, writtenPermissions.intValue == originalPermissions.intValue else {
            throw Failure.settingsChanged
        }
    }

    /// Exposed for fixture tests. The cache format never includes the raw session ID.
    private static func parseStatusLine(_ data: Data, sampledAt: Date, profile: String? = nil) throws -> CachedSample {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = object["rate_limits"] as? [String: Any] else { throw Failure.invalidStatusLine }

        let definitions: [(String, String)] = [("five_hour", "5h"), ("seven_day", "7d")]
        var quotas: [CachedQuota] = []
        for (key, window) in definitions {
            guard let fields = limits[key] as? [String: Any],
                  let used = fields["used_percentage"] as? NSNumber,
                  CFGetTypeID(used) != CFBooleanGetTypeID() else { continue }
            let percentUsed = used.doubleValue
            guard percentUsed.isFinite, (0...100).contains(percentUsed) else { continue }
            let reset: Date? = (fields["resets_at"] as? NSNumber).flatMap { number in
                guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
                let seconds = number.doubleValue
                guard seconds.isFinite, seconds > sampledAt.timeIntervalSince1970 else { return nil }
                return Date(timeIntervalSince1970: seconds)
            }
            if fields["resets_at"] != nil, reset == nil { continue }
            let label = window == "5h" ? "Five Hour Limit" : "Seven Day Limit"
            quotas.append(CachedQuota(id: "claude-\(window)", group: group, label: label, window: window,
                                      remainingPercent: 100 - percentUsed, resetsAt: reset))
        }
        guard !quotas.isEmpty else { throw Failure.invalidStatusLine }
        let scopeKey: String?
        if let profile = profile?.trimmingCharacters(in: .whitespacesAndNewlines), !profile.isEmpty {
            scopeKey = "claude-profile:" + hash(profile)
        } else if let sessionID = object["session_id"] as? String, !sessionID.isEmpty {
            scopeKey = "claude-session:" + hash(sessionID)
        } else {
            scopeKey = nil
        }
        let cost = object["cost"] as? [String: Any]
        let apiDuration = (cost?["total_api_duration_ms"] as? NSNumber).flatMap {
            CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue
        }
        return CachedSample(sampledAt: sampledAt, scopeKey: scopeKey,
                            totalAPIDurationMs: apiDuration.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
                            quotas: quotas)
    }

    private static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func sharedProfileFromEnvironment() -> String? {
        if let value = ProcessInfo.processInfo.environment["AGENT_HOURGLASS_CLAUDE_PROFILE"],
           !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return UserDefaults.standard.string(forKey: "claudeRhythmProfile")
    }

    private static var sampleURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodexReset/ClaudeStatusLine/latest.json")
    }

    private static func decodeSettings(_ data: Data) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.malformedSettings
        }
        return value
    }

    private static func readSettingsData(at url: URL) throws -> Data {
        do { return try Data(contentsOf: url) }
        catch {
            let cocoa = error as NSError
            guard cocoa.domain == NSCocoaErrorDomain, cocoa.code == NSFileReadNoSuchFileError else {
                throw Failure.malformedSettings
            }
            return Data("{}".utf8)
        }
    }

    private static func settingsPermissions(_ url: URL) throws -> NSNumber {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0o600 }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let value = attributes[.posixPermissions] as? NSNumber else { throw Failure.malformedSettings }
        return value
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static let wrapperSource = #"""
#!/usr/bin/python3
import json
import os
import subprocess
import sys

app, backup = sys.argv[1], sys.argv[2]
payload = sys.stdin.buffer.read()

def current_app_executable(path):
    if os.path.isfile(path):
        return path
    bundle = os.path.dirname(os.path.dirname(os.path.dirname(path)))
    candidates = [
        os.path.join(os.path.dirname(bundle), "Agent uasge Hourglass.app", "Contents", "MacOS", "CodexReset"),
        os.path.expanduser("~/Applications/Agent uasge Hourglass.app/Contents/MacOS/CodexReset"),
        "/Applications/Agent uasge Hourglass.app/Contents/MacOS/CodexReset",
    ]
    for candidate in candidates:
        if os.path.isfile(candidate):
            return candidate
    return path

try:
    subprocess.run([current_app_executable(app), "--claude-statusline-capture"], input=payload,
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

    private static let legacyV022WrapperSource = #"""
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
}
