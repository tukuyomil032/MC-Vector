// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import FilesKit
import GlassKit
import MCVectorCore
import SwiftUI

/// Entry point. The cross-edition lock is checked before SwiftUI starts, so a
/// refused launch never creates a window or touches shared data (NAT-010).
/// Showing the alert from an app delegate is too late: SwiftUI creates the
/// windows while the alert's modal loop is running.
@main
enum Launcher {
    @MainActor
    static func main() {
        Preflight.run()
        #if DEBUG
            if BackgroundRun.isRequested(ProcessInfo.processInfo.environment) { BackgroundRun.start() }
            if PartsRenderer.isRequested { PartsRenderer.runAndExit() }
        #endif
        MCVectorApp.main()
    }
}

@MainActor
enum Preflight {
    static func run() {
        do {
            switch try CoreClient.start() {
            case .ready:
                // The core is started, so config.json can be read (NAT-008).
                L10n.configure(locale: CoreClient.configLocale())
                if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                    CoreClient.setAppVersion(version)
                }
                return
            case .heldByOther(let owner):
                // The other edition holds the data folder: never read config.json here.
                L10n.configure(locale: nil)
                prepareForAlert()
                OtherEditionAlert.run(owner: owner)
                exit(0)
            }
        } catch {
            L10n.configure(locale: nil)
            prepareForAlert()
            StartupFailureAlert.run(error: error)
            exit(1)
        }
    }

    /// NSAlert needs the shared application and a regular activation policy
    /// to come to the front before NSApplication.run() has been called.
    private static func prepareForAlert() {
        NSApplication.shared.setActivationPolicy(.regular)
    }
}

struct MCVectorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppState()
    @State private var feedback: FeedbackCenter
    @State private var runtime: ServerRuntime
    /// The app's one ngrok tunnel, shared by the console and the settings window.
    @State private var ngrok: NgrokModel
    /// Native update state and Sparkle controller, shared with Settings.
    @State private var updater: AppUpdater
    /// Whether the AI assistant is open, and in the main window's panel or its own window.
    @State private var assistant = AssistantPresentation()
    /// The welcome tour: opens by itself once, and from Settings > About.
    @State private var onboarding = OnboardingCoordinator()
    /// The new features: open by themselves once after an update to a stable version.
    @State private var whatsNew: WhatsNewCoordinator
    /// Haptic taps when glass splits or joins (Settings > General, off by default).
    @AppStorage(Self.glassHapticsKey) private var glassHaptics = false
    nonisolated static let glassHapticsKey = "glass.haptics"

    init() {
        #if DEBUG
            Self.traceGlassMotion()
        #endif
        let feedback = FeedbackCenter()
        _feedback = State(initialValue: feedback)
        _runtime = State(initialValue: ServerRuntime(feedback: feedback))
        let ngrokService = CoreNgrokService()
        let ngrok = NgrokModel(service: ngrokService)
        ngrokService.subscribe(ngrok)
        _ngrok = State(initialValue: ngrok)
        // Before the updater: it leaves the trace that tells an update from a first launch.
        _whatsNew = State(initialValue: WhatsNewCoordinator())
        _updater = State(initialValue: AppUpdater())
    }

    #if DEBUG
        /// MCVECTOR_GLASS_LOG=<file> writes GlassKit's motion trace there
        /// (debug captures that chase a glass animation bug).
        private static func traceGlassMotion() {
            guard let path = ProcessInfo.processInfo.environment["MCVECTOR_GLASS_LOG"], !path.isEmpty else { return }
            guard GlassDebug.sink == nil else { return }
            FileManager.default.createFile(atPath: path, contents: nil)
            guard let handle = FileHandle(forWritingAtPath: path) else { return }

            let menuTrackingObservers = [
                NotificationCenter.default.addObserver(
                    forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
                ) { notification in
                    nonisolated(unsafe) let menu = notification.object as? NSMenu
                    let items = MainActor.assumeIsolated { Self.describe(menu) }
                    GlassDebug.log("menu.didBeginTracking", "items=\(items)")
                },
                NotificationCenter.default.addObserver(
                    forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main
                ) { notification in
                    nonisolated(unsafe) let menu = notification.object as? NSMenu
                    let items = MainActor.assumeIsolated { Self.describe(menu) }
                    GlassDebug.log("menu.didEndTracking", "items=\(items)")
                },
            ]

            GlassDebug.sink = { [handle, menuTrackingObservers] line in
                _ = menuTrackingObservers
                handle.write(Data((line + "\n").utf8))
            }
        }

        /// A menu's items as "title[action]", to tell AppKit's own menus apart.
        @MainActor
        private static func describe(_ menu: NSMenu?) -> [String] {
            menu?.items.map { "\($0.title)[\($0.action.map(NSStringFromSelector) ?? "-")]" } ?? []
        }
    #endif

    var body: some Scene {
        // One window, like the Tauri app (ui-parity-a D1). Minimum 720x520, default 1200x800.
        Window("MC-Vector", id: "main") {
            RootView()
                .environment(app)
                .environment(feedback)
                .environment(runtime)
                .environment(ngrok)
                .environment(updater)
                .environment(assistant)
                .environment(onboarding)
                .environment(whatsNew)
                .frame(minWidth: 720, minHeight: 520)
                // Numbers and dates follow the app language, not the system's.
                .environment(\.locale, Locale(identifier: L10n.language))
                .appGlass(haptics: glassHaptics)
                .onAppear { appDelegate.attach(app: app, feedback: feedback, runtime: runtime) }
        }
        .defaultSize(width: 1200, height: 800)
        // No state restoration: the app keeps its own route and server, and
        // AppKit has crashed laying out the restored windows' toolbars
        // (NSToolbarItemViewer minSize) before the app had loaded its servers.
        .restorationBehavior(.disabled)
        .commands {
            ShellCommands(app: app, updater: updater)
            FilesCommands(
                language: { L10n.language }, rootTitle: { L10n.t("native.files.menu.serverFolder") })
            EditorCommands()
        }

        // The app's settings and one server's General Settings and properties
        // (⌘, opens the App tile, ⌘; the Server tile).
        Window(L10n.t("nav.settings"), id: SettingsWindow.windowID) {
            SettingsWindow()
                .environment(app)
                .environment(runtime)
                .environment(ngrok)
                .environment(updater)
                .environment(assistant)
                .environment(onboarding)
                .environment(\.locale, Locale(identifier: L10n.language))
                .appGlass(haptics: glassHaptics)
        }
        .defaultSize(width: 900, height: 680)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)

        // The AI assistant in its own window: its default place when Settings says so, or
        // for now after the switch button (pressing it again puts it back in the panel).
        Window(L10n.t("native.assistant.title"), id: AssistantWindow.windowID) {
            AssistantWindow()
                .environment(app)
                .environment(runtime)
                .environment(assistant)
                .environment(\.locale, Locale(identifier: L10n.language))
                .appGlass(haptics: glassHaptics)
        }
        .defaultSize(width: 560, height: 760)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)

        #if DEBUG
            // Develop › UI Playground (⌥⌘P): MC-Vector's own parts on their own.
            Window("UI Playground", id: PlaygroundWindow.windowID) {
                PlaygroundWindow()
                    .environment(assistant)
                    .environment(\.locale, Locale(identifier: L10n.language))
                    .appGlass(haptics: glassHaptics)
            }
            .defaultSize(width: 1180, height: 760)
            .restorationBehavior(.disabled)

            // The Files toolbar candidates need a real window toolbar.
            Window("Files Sample", id: FilesSampleWindow.windowID) {
                FilesSampleWindow()
                    .environment(\.locale, Locale(identifier: L10n.language))
                    .appGlass(haptics: glassHaptics)
            }
            .defaultSize(width: 1100, height: 720)
            .restorationBehavior(.disabled)
        #endif
    }
}

/// Menu commands that carry React's keyboard shortcuts (ui-parity-a D11).
struct ShellCommands: Commands {
    let app: AppState
    let updater: AppUpdater
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // One Settings window holds the app's and the servers' settings.
        CommandGroup(replacing: .appSettings) {
            Button(L10n.t("native.menu.settings")) { app.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(after: .appSettings) {
            Button(L10n.t("native.menu.checkForUpdates")) { updater.checkForUpdates() }
                .disabled(!updater.canCheck || updater.isChecking)
        }
        CommandGroup(after: .sidebar) {
            Button(L10n.t("commandPalette.label")) { app.isPaletteOpen.toggle() }
                .keyboardShortcut("k", modifiers: .command)
            Button(L10n.t("native.menu.nextView")) { app.cycleServerView(forward: true) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button(L10n.t("native.menu.previousView")) { app.cycleServerView(forward: false) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Divider()
            Button(L10n.t("native.serverSettings.menu")) { app.openServerSettings() }
                .keyboardShortcut(";", modifiers: .command)
                .disabled(app.servers.isEmpty)
        }
        #if DEBUG
            CommandMenu(playgroundText("開発", "Develop")) {
                Button("UI Playground") { openWindow(id: PlaygroundWindow.windowID) }
                    .keyboardShortcut("p", modifiers: [.command, .option])
            }
        #endif
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKeys: GlobalHotKeys?
    private var autoBackups: AutoBackupScheduler?
    private weak var runtime: ServerRuntime?
    private weak var app: AppState?
    private var isQuitting = false

    /// Starts listening to running servers and registers the system-wide
    /// ⌘⇧S (start/stop) and ⌘⇧R (restart) for the selected server.
    func attach(app: AppState, feedback: FeedbackCenter, runtime: ServerRuntime) {
        guard hotKeys == nil else { return }
        self.app = app
        self.runtime = runtime
        runtime.subscribe()
        let scheduler = AutoBackupScheduler(feedback: feedback)
        scheduler.onChange = { serverID in app.backupsChanged(serverID) }
        scheduler.start()
        autoBackups = scheduler
        hotKeys = GlobalHotKeys { action in
            guard let serverID = app.selectedServerID else { return }
            Task { @MainActor in
                switch action {
                case .startStop: await runtime.toggle(serverID)
                case .restart: await runtime.restart(serverID)
                }
            }
        }
    }

    /// Closing the last window quits, like the Tauri app (ui-parity.md decision).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// ⌘Q and closing the window both come here. With servers running, ask
    /// first (React `use-exit-confirmation`), then stop them all before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting { return .terminateLater }
        if let app, Self.asksToDiscardEdits(hasUnsaved: app.hasUnsavedEditor, isSaving: app.isEditorSaving) {
            // The edits still count as unsaved: the next question can keep the app open.
            guard QuitConfirmation.discardUnsavedEdits() else { return .terminateCancel }
        }
        if app?.hasUnsavedSettings == true {
            guard QuitConfirmation.discardUnsavedSettings() else { return .terminateCancel }
        }
        if let runtime, Self.asksToStopServers(running: runtime.activeServerIDs.count) {
            guard QuitConfirmation.run() else { return .terminateCancel }
        }
        // Also without a running server: the ngrok tunnel can be open on its own.
        isQuitting = true
        // AppKit waits for the reply in a loop of its own. When the quit came from the main queue, as
        // it does from the window's close button, nothing else on that queue runs until then: the
        // work happens off the main actor, and the reply goes to the loop itself.
        Task.detached {
            try? await CoreClient.shutdownAllServers()
            RunLoop.main.perform(inModes: [.default, .modalPanel]) {
                MainActor.assumeIsolated { NSApp.reply(toApplicationShouldTerminate: true) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        return .terminateLater
    }

    /// Unsaved editor changes, or a save still writing, ask before quitting.
    nonisolated static func asksToDiscardEdits(hasUnsaved: Bool, isSaving: Bool) -> Bool {
        hasUnsaved || isSaving
    }

    /// Running servers ask before they are stopped; without one the app quits unasked.
    nonisolated static func asksToStopServers(running: Int) -> Bool { running > 0 }
}
