import SwiftUI
import ServiceManagement

struct SystemSettingsView: View {
    @ObservedObject private var releases = GitHubReleaseCheckService.shared
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L("系统设置")).font(.system(size: 24, weight: .semibold))

            settingsCard(title: L("启动"), subtitle: L("应用默认只显示在菜单栏；打开主面板时显示 Dock 图标。")) {
                Toggle(L("登录时启动"), isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: { updateLoginItem($0) }))
                if loginStatus == .requiresApproval {
                    Text(L("需要在系统设置中批准登录项"))
                        .font(.system(size: 12)).foregroundStyle(.orange)
                    Button(L("打开登录项设置")) { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError { Text(loginError).font(.system(size: 12)).foregroundStyle(.orange) }
            }

            settingsCard(title: L("时间与语言"), subtitle: L("时间和每小时统计使用此 Mac 的时区，并自动遵循夏令时。公告中明确指定的时区仍按原时区换算。")) {
                LabeledContent(L("当前时区"), value: TimeZone.autoupdatingCurrent.identifier)
                LabeledContent(L("当前时间"), value: Date.now.formatted(date: .abbreviated, time: .shortened))
            }

            settingsCard(title: L("更新"), subtitle: L("每天检查一次 GitHub 最新版本。")) {
                switch releases.state {
                case .checking: Text(L("正在检查更新…"))
                case .current(let version): Text(L("已是最新版本 {{0}}", version))
                case .available(let version, let url):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("发现新版本 {{0}}", version))
                        Link(destination: url) { Label(L("查看 GitHub Release"), systemImage: "arrow.up.right.square") }
                    }
                case .failed: Text(L("暂时无法检查更新"))
                }
                if let checkedAt = releases.checkedAt {
                    Text(L("上次检查 {{0}}", checkedAt.formatted(date: .abbreviated, time: .shortened)))
                        .font(.system(size: 11)).foregroundStyle(ink.secondary)
                }
                Button(L("立即检查")) { Task { await releases.checkNow() } }
                    .disabled(releases.state == .checking)
            }
            Spacer(minLength: 0)
        }
        .task { await releases.checkIfDue() }
        .frame(maxWidth: 760, alignment: .leading)
    }

    private func settingsCard<Content: View>(title: String, subtitle: String,
                                               @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).foregroundStyle(ink.secondary)
            content()
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(ink.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func updateLoginItem(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginStatus = SMAppService.mainApp.status
            loginError = nil
        } catch {
            loginStatus = SMAppService.mainApp.status
            loginError = error.localizedDescription
        }
    }

}

enum ReleaseCheckState: Equatable {
    case checking
    case current(String)
    case available(String, URL)
    case failed
}

@MainActor
final class GitHubReleaseCheckService: ObservableObject {
    static let shared = GitHubReleaseCheckService()
    @Published private(set) var state: ReleaseCheckState
    @Published private(set) var checkedAt: Date?
    private var dailyTask: Task<Void, Never>?

    var availableRelease: (version: String, url: URL)? {
        guard case .available(let version, let url) = state else { return nil }
        return (version, url)
    }

    private init() {
        checkedAt = UserDefaults.standard.object(forKey: "lastGitHubReleaseCheck") as? Date
        state = ReleaseChecker.cachedState() ?? .checking
    }

    func startDailyCheck() {
        guard dailyTask == nil else { return }
        dailyTask = Task {
            while !Task.isCancelled {
                await checkIfDue()
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    func checkIfDue() async {
        if let checkedAt, Date.now.timeIntervalSince(checkedAt) < 24 * 60 * 60,
           state != .checking { return }
        await performCheck()
    }

    func checkNow() async { await performCheck() }

    private func performCheck() async {
        state = .checking
        do {
            state = try await ReleaseChecker.check()
            try ReleaseChecker.cache(state)
            checkedAt = .now
            UserDefaults.standard.set(checkedAt, forKey: "lastGitHubReleaseCheck")
        } catch {
            fputs("GitHub release check failed: \(error.localizedDescription)\n", stderr)
            state = .failed
            do {
                try ReleaseChecker.cache(state)
                checkedAt = .now
                UserDefaults.standard.set(checkedAt, forKey: "lastGitHubReleaseCheck")
            } catch {
                fputs("Could not store GitHub release check result: \(error.localizedDescription)\n", stderr)
            }
        }
    }
}

private enum ReleaseChecker {
    private static let repository = "StarrHuang/agent-uasge-hourglass"
    private static let cacheKey = "lastGitHubReleaseResult"

    static func check() async throws -> ReleaseCheckState {
        let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AgentUasgeHourglass", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard let releaseURL = URL(string: release.html_url),
              releaseURL.scheme == "https", releaseURL.host == "github.com",
              let latest = SemanticVersion(release.tag_name),
              let installed = SemanticVersion(installedVersion),
              !release.draft, !release.prerelease else { throw URLError(.cannotParseResponse) }
        return latest > installed ? .available(release.tag_name, releaseURL) : .current(installedVersion)
    }

    static func cachedState() -> ReleaseCheckState? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let cached = try? JSONDecoder().decode(CachedReleaseState.self, from: data) else { return nil }
        return cached.state
    }

    static func cache(_ state: ReleaseCheckState) throws {
        try UserDefaults.standard.set(JSONEncoder().encode(CachedReleaseState(state: state)), forKey: cacheKey)
    }

    private static var installedVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
    }

    private struct CachedReleaseState: Codable {
        enum Kind: String, Codable { case checking, current, available, failed }
        let kind: Kind
        let version: String?
        let url: URL?

        init(state: ReleaseCheckState) {
            switch state {
            case .checking: kind = .checking; version = nil; url = nil
            case .current(let version): kind = .current; self.version = version; url = nil
            case .available(let version, let url): kind = .available; self.version = version; self.url = url
            case .failed: kind = .failed; version = nil; url = nil
            }
        }
        var state: ReleaseCheckState {
            switch kind {
            case .checking: .checking
            case .current: .current(version ?? "")
            case .available: url.map { .available(version ?? "", $0) } ?? .failed
            case .failed: .failed
            }
        }
    }
}

private struct SemanticVersion: Comparable {
    let components: [Int]
    init?(_ value: String) {
        let numeric = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = numeric.split(separator: ".")
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let values = parts.compactMap { Int($0) }
        guard values.count == 3 else { return nil }
        components = values
    }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.components.lexicographicallyPrecedes(rhs.components) }
}
