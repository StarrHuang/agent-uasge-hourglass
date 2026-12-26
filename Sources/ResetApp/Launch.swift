import SwiftUI
import AppKit
@preconcurrency import UserNotifications
import ResetCore

struct ResetDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycle.self) private var lifecycle
    @StateObject private var model: AppModel
    @StateObject private var dashboardWindow: DashboardWindowController
    @AppStorage("appLanguage") private var language = "system"

    init() {
        let proofMode = CommandLine.arguments.contains("--lifecycle-proof")
            || CommandLine.arguments.contains("--lifecycle-proof-open-dashboard")
        let model = AppModel(monitoringEnabled: !proofMode)
        _model = StateObject(wrappedValue: model)
        _dashboardWindow = StateObject(wrappedValue: DashboardWindowController(model: model))
    }

    var body: some Scene {
        MenuBarExtra {
            QuotaPopover(model: model) {
                showDashboard(page: model.page)
            }.id(language)
                .environment(\.locale, AppLanguage.locale)
                .environment(\.timeZone, .autoupdatingCurrent)
        } label: {
            QuotaMenuLabel(model: model).id(language)
                .task {
                    configureReminderNavigation(language: language)
                    model.startMonitoring()
                    GitHubReleaseCheckService.shared.startDailyCheck()
                    if CommandLine.arguments.contains("--lifecycle-proof-open-dashboard") {
                        dashboardWindow.show(page: "dashboard", language: language)
                    }
                }
                .onChange(of: language) { _, newLanguage in
                    configureReminderNavigation(language: newLanguage)
                    dashboardWindow.updateLanguage(newLanguage)
                    Task { await model.reminders.updateLanguage(); await model.checkReminders() }
                }
        }.menuBarExtraStyle(.window)
    }

    private func configureReminderNavigation(language: String) {
        let appModel = model
        let window = dashboardWindow
        model.reminders.openDashboard = { [weak appModel, weak window] in
            appModel?.page = "dashboard"
            window?.show(page: "dashboard", language: language)
        }
        model.reminders.openSubscriptions = { [weak appModel, weak window] in
            appModel?.page = "subscriptions"
            window?.show(page: "subscriptions", language: language)
        }
        model.reminders.openAntigravity = { [weak appModel, weak window] in
            appModel?.page = "antigravity"
            window?.show(page: "antigravity", language: language)
        }
    }

    private func showDashboard(page: String) {
        dashboardWindow.show(page: page, language: language)
    }
}

@MainActor
private final class DashboardWindowController: NSObject, ObservableObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    private var hostingController: NSHostingController<AnyView>?

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func show(page: String, language: String) {
        model.page = page
        let root = dashboardView(language: language)
        if let hostingController {
            hostingController.rootView = root
        } else {
            let host = NSHostingController(rootView: root)
            let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 900)
            let usable = NSWindow.contentRect(forFrameRect: visible.insetBy(dx: 12, dy: 12), styleMask: style)
            let size = NSSize(width: min(1240, usable.width), height: min(860, usable.height))
            let panel = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style,
                                 backing: .buffered, defer: false, screen: screen)
            panel.identifier = NSUserInterfaceItemIdentifier("dashboard")
            panel.title = "Agent uasge Hourglass"
            panel.contentMinSize = NSSize(width: min(960, size.width), height: min(580, size.height))
            panel.isReleasedWhenClosed = false
            panel.contentViewController = host
            panel.delegate = self
            panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2,
                                         y: visible.midY - panel.frame.height / 2))
            hostingController = host
            window = panel
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updateLanguage(_ language: String) {
        guard let hostingController else { return }
        hostingController.rootView = dashboardView(language: language)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        hostingController = nil
        NSApp.setActivationPolicy(.accessory)
    }

    private func dashboardView(language: String) -> AnyView {
        AnyView(Dashboard(model: model).id(language)
            .environment(\.timeZone, .autoupdatingCurrent)
            .environment(\.locale, AppLanguage.locale))
    }
}

@MainActor
private final class AppLifecycle: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }
}

@main
enum Launch {
    @MainActor static func main() async {
        let args = CommandLine.arguments
        if args.contains("--claude-statusline-capture") {
            do {
                let data = FileHandle.standardInput.readDataToEndOfFile()
                try ClaudeSubscriptionClient.captureStatusLineInput(data)
                return
            } catch { exit(1) }
        }
        if args.contains("--connect-claude-statusline") {
            do { try ClaudeSubscriptionClient.enableBridge(); print("Claude Code status line connected."); return }
            catch { fputs("Claude setup: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--evening-status") {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            print("Notification permission:", settings.authorizationStatus.rawValue)
            let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
            for request in pending where request.content.threadIdentifier == EveningNotification.thread {
                if let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() {
                    print("Scheduled evening report: " + SubscriptionReport.localStamp(date))
                }
            }
            return
        }
        if args.contains("--antigravity-probe") {
            do {
                let reading = try await AntigravityClient.fetch()
                print("Antigravity quota read: \(reading.snapshot.quotas.count) windows, \(reading.snapshot.quotas.filter { $0.remainingPercent != nil }.count) measured.")
                exit(0)
            } catch {
                fputs("Antigravity quota unavailable: \(error)\n", stderr)
                exit(1)
            }
        }
        if let index = args.firstIndex(of: "--presentation-proof"), index + 1 < args.count {
            do {
                let stateIndex = args.firstIndex(of: "--proof-state")
                let state = stateIndex.flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "normal"
                let model = try PresentationProof.model(state: state)
                if args.contains("--antigravity") { model.page = "antigravity" }
                if args.contains("--radar") { model.page = "radar" }
                if args.contains("--tokens") { model.page = "tokens" }
                if args.contains("--notifications") { model.page = "notifications" }
                if args.contains("--menu-label") {
                    let light = args.contains("--light")
                    try renderView(QuotaMenuLabel(model: model).fixedSize().padding(6)
                        .background(light ? Color.white : Color.black)
                        .environment(\.colorScheme, light ? .light : .dark), destination: args[index + 1],
                        size: NSSize(width: 140, height: 32))
                } else {
                    try render(model: model, destination: args[index + 1], popover: args.contains("--popover"), narrow: args.contains("--narrow"))
                }
                print("Rendered synthetic presentation (monitoring disabled): " + state)
                exit(0)
            } catch { fputs("Presentation proof failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if let index = args.firstIndex(of: "--ride-proof"), index + 1 < args.count {
            do {
                let stateIndex = args.firstIndex(of: "--ride-state")
                let state = stateIndex.flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "slow"
                try renderView(RideProofScene(state: state), destination: args[index + 1],
                               size: NSSize(width: args.contains("--narrow") ? 650 : 900, height: state == "reminder" ? 620 : 540))
                print("Rendered synthetic ride proof (no account/history/notification I/O): " + state)
                exit(0)
            } catch { fputs("Ride proof failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--menu-probe") {
            do {
                NSApplication.shared.setActivationPolicy(.prohibited)
                let model = AppModel()
                let snapshot = try await Task.detached { try CodexAppServerClient().fetchSnapshot() }.value
                model.snapshot = snapshot
                model.history = try QuotaHistoryStore().load(accountKey: snapshot.accountKey)
                model.radar = try await RadarData.fetch()
                model.bankedResets = try await BankedResetReader().read(accountKey: snapshot.accountKey)
                model.now = Date()
                let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                let width = (model.menuBarTitle as NSString).size(withAttributes: [.font: font]).width
                let nativeWidth = NSHostingView(rootView: QuotaMenuLabel(model: model).fixedSize()).fittingSize.width
                print(String(decoding: try JSONSerialization.data(withJSONObject:
                    ["title": model.menuBarTitle, "textWidthPoints": width, "nativeLabelWidthPoints": nativeWidth,
                     "logoWidthPoints": 15, "help": model.menuBarHelp],
                    options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
                exit(0)
            } catch { fputs("Menu probe failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--banked-probe") {
            do {
                let quota = try await Task.detached { try CodexAppServerClient().fetchSnapshot() }.value
                let stored = try await BankedResetReader().read(accountKey: quota.accountKey)
                let payload: [String: Any] = ["availableCount": stored.cards.count,
                    "expiresAtLocal": stored.cards.map { L(ResetTimeDisplay.local($0.expiresAt)) }]
                print(String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
                exit(0)
            } catch { fputs("Banked reset probe failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--radar-probe") {
            do {
                let radar = try await RadarData.fetch()
                let now = Date()
                let advice = ExtraResetAdvice.evaluate(radar, now: now)
                let payload: [String: Any] = [
                    "state": String(describing: advice.state), "basis": advice.targetName,
                    "deadline": advice.deadline.map { ISO8601DateFormatter().string(from: $0) } ?? "unknown",
                    "remaining": advice.deadline.map { L(ResetTimeDisplay.remaining(until: $0, now: now)) } ?? L("时间未明确"),
                    "conversion": advice.conversionNote ?? L("无文字换算"),
                    "source": advice.sourceURL?.absoluteString ?? "unknown"
                ]
                print(String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
                exit(0)
            } catch { fputs("Radar probe failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--tokens-probe") {
            do {
                let report = try await LocalTokenUsageReader().read(now: Date())
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .custom { date, encoder in
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    var container = encoder.singleValueContainer()
                    try container.encode(formatter.string(from: date))
                }
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                print(String(decoding: try encoder.encode(report), as: UTF8.self))
                exit(0)
            } catch { fputs("Token probe failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if args.contains("--probe") {
            do {
                let snapshot = try await Task.detached { try CodexAppServerClient().fetchSnapshot() }.value
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                print(String(decoding: try encoder.encode(snapshot), as: UTF8.self))
                exit(0)
            } catch { fputs("Quota probe failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if let index = args.firstIndex(of: "--render-proof"), index + 1 < args.count {
            do {
                let model = AppModel()
                if args.contains("--tokens") {
                    await model.refreshTokens()
                    model.page = "tokens"
                } else { await model.refresh() }
                if args.contains("--antigravity") { model.page = "antigravity" }
                if args.contains("--radar") { model.page = "radar" }
                try render(model: model, destination: args[index + 1], popover: args.contains("--popover"), narrow: args.contains("--narrow"))
                print("Rendered native view: \(args[index + 1])")
                if let error = model.error { fputs("\(error)\n", stderr); exit(1) }
                if args.contains("--tokens"), let error = model.tokenError { fputs("\(error)\n", stderr); exit(1) }
                exit(0)
            } catch { fputs("Render failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if !args.contains("--lifecycle-proof") && !args.contains("--lifecycle-proof-open-dashboard") {
            do { try ClaudeSubscriptionClient.migrateOwnedBridgeWrapper() }
            catch { fputs("Claude bridge migration: \(error.localizedDescription)\n", stderr) }
        }
        ResetDesktopApp.main()
    }
    @MainActor static func render(model: AppModel, destination: String, popover: Bool = false, narrow: Bool = false) throws {
        let size = popover ? NSSize(width: 420, height: min(695, (NSScreen.main?.visibleFrame.height ?? 900) - 80)) : NSSize(width: narrow ? 960 : 1260, height: narrow ? 640 : model.page == "radar" ? 1000 : 1170)
        try renderView(Group {
            if popover { QuotaPopover(model: model, openDashboard: {}) }
            else { Dashboard(model: model) }
        }, destination: destination, size: size)
    }
    @MainActor static func renderView<V: View>(_ root: V, destination: String, size: NSSize) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: root.environment(\.timeZone, .autoupdatingCurrent)
            .environment(\.locale, AppLanguage.locale).preferredColorScheme(.dark))
        view.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw NSError(domain: "Render", code: 1, userInfo: [NSLocalizedDescriptionKey: L("无法创建原生截图")])
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Render", code: 2)
        }
        try data.write(to: URL(fileURLWithPath: destination), options: .atomic)
    }
}
