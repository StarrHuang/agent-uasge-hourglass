import AppKit
import CryptoKit
import Darwin
import Foundation
import ResetCore
import Security

/// Prefer the signed CLI. Older desktop clients can also provide a local summary.
struct AntigravityClient {
    enum Failure: Error { case notRunning, processNotFound, tokenNotFound, unavailable }

    static func issue(_ error: Error) -> String {
        switch error {
        case Failure.notRunning, Failure.tokenNotFound, Failure.processNotFound:
            return "请安装并登录 Antigravity CLI，然后运行 agy usage --json 检查额度。"
        case AntigravityCLI.Failure.invalidSignature:
            return "无法验证 agy 的 Google 签名，请重新安装官方 CLI。"
        case AntigravityCLI.Failure.timedOut:
            return "Antigravity 查询超时，请检查网络后刷新。"
        case AntigravityCLI.Failure.commandFailed:
            return "agy 查询失败，请在终端运行 agy usage --json 检查登录和网络。"
        case is DecodingError, is AntigravityQuotaError, AntigravityCLI.Failure.invalidOutput:
            return "Antigravity 未返回可识别的额度窗口，请检查 CLI 版本。"
        default:
            return "无法读取 Antigravity 额度，请确认应用已登录后重试。"
        }
    }

    struct Reading: Sendable {
        let session: String
        let accountScope: String
        let snapshot: AntigravityQuotaSnapshot
    }

    nonisolated static func fetch() async throws -> Reading {
        do {
            let data = try AntigravityCLI.run(["usage", "--json"])
            let snapshot = try AntigravityQuotaSnapshot(data: data)
            let profile = UserDefaults.standard.string(forKey: "antigravityRhythmProfile") ?? ""
            let scope = profile.isEmpty ? "session:" + AntigravityCLI.session
                : "scope:" + SHA256.hash(data: Data(("profile:" + profile).utf8)).map { String(format: "%02x", $0) }.joined()
            return Reading(session: AntigravityCLI.session, accountScope: scope, snapshot: snapshot)
        } catch AntigravityCLI.Failure.notInstalled {
            return try await desktopReading()
        }
    }

    /// 限定为应用进程的直接子进程，并通过内核路径确认可执行文件。
    private nonisolated static func desktopReading() async throws -> Reading {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.antigravity")
        guard !apps.isEmpty else { throw Failure.notRunning }
        guard apps.count == 1, let app = apps.first, let bundle = app.bundleURL,
              let started = app.launchDate else { throw Failure.unavailable }
        let parent = app.processIdentifier
        let executable = bundle.appendingPathComponent("Contents/Resources/bin/language_server").resolvingSymlinksInPath().path
        let children = try command("/bin/ps", ["-ax", "-o", "pid=,ppid="])
        let candidates = children.split(separator: "\n").compactMap { row -> pid_t? in
            let fields = row.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, Int32(fields[1]) == parent else { return nil }
            return Int32(fields[0])
        }.filter { pid in
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            return String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) == executable
        }
        guard candidates.count == 1, let pid = candidates.first else { throw Failure.processNotFound }
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess,
              let code,
              SecRequirementCreateWithString(#"anchor apple generic and identifier "language_server" and certificate leaf[subject.OU] = "EQHXZ8M8AV""# as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw Failure.processNotFound }
        let arguments = try command("/bin/ps", ["-ww", "-p", "\(pid)", "-o", "command="])
            .split(whereSeparator: \.isWhitespace)
        guard let index = arguments.firstIndex(of: "--csrf_token"),
              index + 1 < arguments.count else { throw Failure.tokenNotFound }
        let token = arguments[index + 1]
        guard !token.isEmpty, !token.hasPrefix("--") else { throw Failure.unavailable }
        let listeners = try command("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(pid)", "-iTCP", "-sTCP:LISTEN", "-Fn"])
        let ports = Set(listeners.split(separator: "\n").compactMap { row -> UInt16? in
            guard row.hasPrefix("n127.0.0.1:") else { return nil }
            return UInt16(row.dropFirst("n127.0.0.1:".count))
        })
        let sessionKey = "\(parent):\(started.timeIntervalSince1970)"
        let certificate = Bundle.main.url(forResource: "antigravity-local", withExtension: "pem")
            ?? URL(fileURLWithPath: "Sources/ResetApp/Resources/antigravity-local.pem")
        // 只访问该签名进程的回环监听端口。curl 以固定证书验证 TLS，不读用户配置、不走代理、不跟随重定向。
        guard token.utf8.allSatisfy({ (33...126).contains($0) && $0 != 34 && $0 != 92 }) else {
            throw Failure.tokenNotFound
        }
        let header = Data("header = \"X-Codeium-Csrf-Token: \(token)\"\n".utf8)
        for port in ports.sorted().prefix(3) {
            try Task.checkCancellation()
            let url = "https://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"
            do {
                let body = try command("/usr/bin/curl", ["-q", "--config", "-", "--noproxy", "*",
                    "--proto", "=https", "--silent", "--fail", "--max-time", "4",
                    "--max-filesize", "1048576", "--cacert", certificate.path,
                    "--header", "Content-Type: application/json", "--header", "Connect-Protocol-Version: 1",
                    "--data", #"{"forceRefresh":true}"#, url], input: header)
                let data = Data(body.utf8)
                let snapshot = try AntigravityQuotaSnapshot(data: data)
                // 有账户标识时只留散列；没有时，历史仅限本次桌面会话。
                struct Identity: Decodable {
                    let userId: String?
                    let email: String?
                }
                struct Envelope: Decodable { let response: Identity }
                let identity = try JSONDecoder().decode(Envelope.self, from: data).response
                let id = [identity.userId, identity.email].compactMap { $0 }.first { !$0.isEmpty }
                let profile = UserDefaults.standard.string(forKey: "antigravityRhythmProfile")
                let scope = (id.map { "account:" + $0 } ?? profile.flatMap { $0.isEmpty ? nil : "profile:" + $0 }).map {
                    "scope:" + SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined()
                }
                    ?? "session:" + sessionKey
                return Reading(session: sessionKey, accountScope: scope, snapshot: snapshot)
            } catch {
                // 同一语言服务可有多个监听端口；只有可解码的额度响应才算成功。
                continue
            }
        }
        throw Failure.unavailable
    }

    /// 仅运行固定系统工具；不输出进程参数或本地令牌。
    private static func command(_ executable: String, _ args: [String], input: Data? = nil) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let stdin = input.map { _ in Pipe() }
        if let stdin { process.standardInput = stdin }
        try process.run()
        if let stdin, let input {
            defer { try? stdin.fileHandleForWriting.close() }
            try stdin.fileHandleForWriting.write(contentsOf: input)
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unavailable }
        return String(decoding: data, as: UTF8.self)
    }

}
