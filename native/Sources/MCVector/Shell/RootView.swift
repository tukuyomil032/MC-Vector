// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The main window: a standard sidebar + detail split view.
/// The sidebar is collapsed and expanded with the system sidebar button.
struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(ServerRuntime.self) private var runtime
    @Environment(NgrokModel.self) private var ngrok
    @Environment(AssistantPresentation.self) private var assistant
    @Environment(AppUpdater.self) private var updater
    @Environment(OnboardingCoordinator.self) private var onboarding
    @Environment(WhatsNewCoordinator.self) private var whatsNew
    @Environment(\.openWindow) private var openWindow
    /// Starts with the sidebar shown; the system sidebar button toggles it.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// Changes as the sidebar starts to move, for the content's blur.
    @State private var sidebarMoves = SidebarMoves()

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .background { SidebarCollapseReader(moves: $sidebarMoves) }
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            ContentRouter()
                // 0.73 s, a little longer than the sidebar takes to open or close.
                .glassBlurPulse(sidebarMoves.count, hold: 0.48, radius: 10)
                // Toasts sit just below the toolbar, centered on the content.
                .overlay(alignment: .top) { ToastHUD(feedback: feedback) }
                .serverToolbar()
                .sheet(isPresented: $app.isPaletteOpen) { CommandPaletteSheet() }
        }
        // The AI assistant's right-hand panel (or its own window), on the whole split view: on
        // the detail column it fought the Files view's own toolbar and the window's layout
        // looped until AppKit stopped the app (even with the panel closed).
        #if DEBUG
            // AppKit's toolbar customization palette is checked without the inspector host.
            .assistantPanel(isEnabled: CaptureState.requestedID != "VERIFY-customize-toolbar")
        #else
            .assistantPanel()
        #endif
        // The Settings window takes the request itself once it is open.
        .onChange(of: app.settingsRequest) { _, request in
            if request != nil { openWindow(id: SettingsWindow.windowID) }
        }
        #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .openPlayground)) { _ in
                openWindow(id: PlaygroundWindow.windowID)
            }
        #endif
        .background { GuideAnchor(name: .window, targets: onboarding.guide.targets) }
        .background { WindowAccessor { MainWindowClosing.install(on: $0, app: app) } }
        .onChange(of: onboarding.guide.sidebarRequests) {
            withAnimation(Motion.standard) { columnVisibility = .all }
        }
        .onChange(of: onboarding.showsTour || onboarding.guide.isRunning) { _, isGuided in
            if isGuided { whatsNew.close() }
        }
        .feedbackHost(feedback)
        .sheet(item: $app.activeSheet) { sheet in
            switch sheet {
            case .addServerChoice:
                AddServerChoiceSheet()
            case .addServer:
                #if DEBUG
                    CreateServerSheet(model: CaptureState.takeCreateServerModel() ?? CreateServerModel())
                #else
                    CreateServerSheet()
                #endif
            case .serverEula(let serverID):
                ServerEulaSheet(serverID: serverID)
            case .importServer:
                #if DEBUG
                    ImportServerSheet(model: CaptureState.takeImportServerModel() ?? ImportServerModel())
                #else
                    ImportServerSheet()
                #endif
            default:
                ShellSheetPlaceholder(sheet: sheet)
            }
        }
        .onChange(of: runtime.pendingEula) { _, pending in
            if let pending { app.activeSheet = .serverEula(serverID: pending.serverID) }
        }
        .alert(
            L10n.t("native.java.missingTitle"),
            isPresented: Binding(get: { runtime.pendingJava != nil }, set: { if !$0 { runtime.pendingJava = nil } }),
            presenting: runtime.pendingJava
        ) { pending in
            Button(L10n.t("native.java.downloadAndStart", ["major": pending.required])) {
                Task { await runtime.downloadJavaAndStart(pending) }
            }
            .keyboardShortcut(.defaultAction)
            Button(L10n.t("native.java.startWithSystem")) {
                Task { await runtime.startWithSystemJava(pending) }
            }
            Button(L10n.t("common.cancel"), role: .cancel) { runtime.pendingJava = nil }
        } message: { pending in
            Text(javaMissingMessage(pending))
        }
        .task {
            runtime.serverProfile = { [app] id in app.servers.first { $0.id == id } }
            await app.reloadServers()
            greet(onboarding, whatsNew)
            #if DEBUG
                if CaptureState.requestedID == "STRESS-assistant-toolbar" {
                    await assistantToolbarStress()
                } else if CaptureState.requestedID == "LIVE-assistant" {
                    await LiveAssistantCheck.run(app: app, assistant: assistant)
                } else if CaptureState.requestedID == "LIVE-history" {
                    await LiveHistoryCheck.run(app: app, runtime: runtime, assistant: assistant)
                } else if CaptureState.requestedID == "LIVE-tools" {
                    await LiveToolsCheck.run(app: app, runtime: runtime, assistant: assistant)
                } else if let film = CaptureState.requestedID, film.hasPrefix("TOURFILM-") {
                    await CaptureState.showFilm(film, app: app, runtime: runtime, assistant: assistant)
                } else if let requested = CaptureState.requestedID {
                    // "<ID>-assistant" captures <ID> with the assistant's panel open.
                    let (id, opensAssistant) = CaptureState.splitAssistantSuffix(requested)
                    if opensAssistant { assistant.isOpen = true }
                    CaptureState.openTour = { showTour($0, startsAt: $1) }
                    CaptureState.greet = { greet($0, $1) }
                    CaptureState.onboarding = onboarding
                    await CaptureState.apply(
                        id, app: app, feedback: feedback, runtime: runtime, ngrok: ngrok
                    )
                }
            #endif
        }
    }

    /// What opens by itself at launch: only one of the tour, the setup guide and the new features.
    private func greet(_ onboarding: OnboardingCoordinator, _ whatsNew: WhatsNewCoordinator) {
        whatsNew.prepare(mayHaveServers: app.mayHaveServers)
        if onboarding.opensTourAtLaunch {
            showTour(onboarding)
        } else if onboarding.takesGuideAtLaunch(hasServers: app.mayHaveServers) {
            onboarding.guide.start(app: app, runtime: runtime)
        } else {
            Task {
                await whatsNew.showWhenReady(over: { Self.mainWindow }, moment: { moment(onboarding) })
            }
        }
    }

    private func showTour(_ onboarding: OnboardingCoordinator, startsAt page: TourPage? = nil) {
        onboarding.showTour(
            hasServers: app.mayHaveServers, updater: updater, assistant: assistant, startsAt: page,
            startGuide: { onboarding.guide.start(app: app, runtime: runtime) },
            openAbout: { app.openSettings(.app(.about)) })
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }
    }

    private func moment(_ onboarding: OnboardingCoordinator) -> WhatsNewMoment {
        let window = Self.mainWindow
        return WhatsNewMoment(
            isInFront: NSApp.isActive && window?.isKeyWindow == true,
            hasSheet: app.activeSheet != nil || app.isPaletteOpen || feedback.modal != nil
                || window?.attachedSheet != nil,
            isTyping: (window?.firstResponder as? NSTextView)?.isEditable == true,
            isGuided: onboarding.showsTour || onboarding.guide.isRunning)
    }
}

#if DEBUG
    extension RootView {
        /// STRESS-assistant-toolbar: what a person does that crashed the toolbar — open and
        /// close the assistant's panel, and switch between the Files view and others, many
        /// times. Logs each step to stderr; the app dying shows where.
        /// Prints the reason and call stack of an exception AppKit reports (it crashes the app
        /// right after, from layout, without logging the reason).
        static func logReportedExceptions() {
            guard let method = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.reportException(_:)))
            else { return }
            typealias Report = @convention(c) (NSApplication, Selector, NSException) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Report.self)
            let block: @convention(block) (NSApplication, NSException) -> Void = { app, exception in
                let text =
                    "[stress] EXCEPTION \(exception.name.rawValue): \(exception.reason ?? "")\n"
                    + exception.callStackSymbols.prefix(25).joined(separator: "\n") + "\n"
                CaptureState.signal(text)
                original(app, #selector(NSApplication.reportException(_:)), exception)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }

        func assistantToolbarStress() async {
            Self.logReportedExceptions()
            let env = ProcessInfo.processInfo.environment
            let pause = Int(env["STRESS_PAUSE_MS"] ?? "") ?? 450
            let width = Double(env["STRESS_WIDTH"] ?? "") ?? 1200
            let switches = env["STRESS_SWITCH"] == "1"
            // Started from a script the app stays behind until it is activated, like captures do
            // in CaptureState.apply (otherwise the run waited for a click on the Dock icon).
            NSApp.activate()
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                var frame = window.frame
                frame.size.width = width
                window.setFrame(frame, display: true)
                window.makeKeyAndOrderFront(nil)
            }
            if env["STRESS_SCENARIO"] == "plugins" {
                await pluginsToolbarStress(pause: pause)
                return
            }
            let routes: [AppRoute] = [.files, .plugins, .files, .dashboard, .files, .console]
            app.navigate(to: .files)
            try? await Task.sleep(for: .seconds(1.5))
            for round in 0..<8 {
                for route in routes {
                    app.navigate(to: route)
                    CaptureState.signal("[stress] round \(round) route \(route)")
                    try? await Task.sleep(for: .milliseconds(pause))
                    if switches, round % 2 == 1 {
                        assistant.switchPlacement()
                        CaptureState.signal("[stress] placement \(assistant.placement)")
                    } else {
                        assistant.toggleOpen()
                        CaptureState.signal("[stress] panel \(assistant.isOpen)")
                    }
                    try? await Task.sleep(for: .milliseconds(pause))
                }
            }
            CaptureState.signal("[stress] done")
        }

        /// STRESS_SCENARIO=plugins: with the panel open, go to Plugins and back many times,
        /// switching Browse and Installed while the lists load.
        private func pluginsToolbarStress(pause: Int) async {
            func log(_ text: String) { CaptureState.signal("[stress] \(text)") }
            let other = AppRoute(rawValue: ProcessInfo.processInfo.environment["STRESS_FROM"] ?? "") ?? .dashboard
            app.navigate(to: other)
            if ProcessInfo.processInfo.environment["STRESS_PANEL"] != "0", !assistant.isOpen { assistant.toggleOpen() }
            try? await Task.sleep(for: .seconds(1.5))
            for round in 0..<10 {
                app.navigate(to: .plugins)
                log("round \(round) plugins")
                for _ in 0..<3 {
                    try? await Task.sleep(for: .milliseconds(pause))
                    if let plugins = app.shownPlugins {
                        plugins.tab = plugins.tab == .browse ? .installed : .browse
                        log("tab \(plugins.tab)")
                    }
                }
                try? await Task.sleep(for: .milliseconds(pause))
                app.navigate(to: other)
                log("round \(round) \(other)")
                try? await Task.sleep(for: .milliseconds(pause))
            }
            log("done")
        }
    }
#endif

/// Sheets that later phases implement (add/import server, EULA, update, Java, upgrade wizard).
private struct ShellSheetPlaceholder: View {
    let sheet: ActiveSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(sheet.id, systemImage: "hammer", description: Text(L10n.t("native.notPorted")))
            HStack {
                Spacer()
                Button(L10n.t("common.close")) { dismiss() }
                    .glassButtonStyle()
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 440, height: 260)
    }
}

extension RootView {
    /// "E2E Server (1.21.10) needs Java 21. The system Java is 17."
    fileprivate func javaMissingMessage(_ pending: ServerRuntime.PendingJava) -> String {
        Self.missingJavaText(pending, servers: app.servers)
    }

    static func missingJavaText(_ pending: ServerRuntime.PendingJava, servers: [ServerProfile]) -> String {
        let server = servers.first { $0.id == pending.serverID }
        var text = L10n.t(
            "native.java.missingMessage",
            ["name": server?.name ?? "", "version": server?.version ?? "", "major": pending.required])
        if let system = pending.systemMajor {
            text += "\n" + L10n.t("native.java.missingSystem", ["major": system])
        } else {
            text += "\n" + L10n.t("native.java.missingNoSystem")
        }
        return text
    }
}
