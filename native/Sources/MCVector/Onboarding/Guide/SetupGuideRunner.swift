// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SwiftUI

/// Leads a person through the real app until their first server runs. It reads what the app shows
/// about 30 times a second, asks `SetupGuide` for the step, and lights the control that belongs to it.
@MainActor
@Observable
final class SetupGuideRunner {
    private(set) var isRunning = false
    /// Goes up when Add Server is needed and the sidebar is closed.
    private(set) var sidebarRequests = 0
    @ObservationIgnored let targets = GuideTargets()
    @ObservationIgnored private(set) var guide = SetupGuide()
    @ObservationIgnored private let spotlight = SpotlightWindow()
    /// The step whose screen was opened last.
    @ObservationIgnored private var enteredStep: SetupGuide.Step?
    @ObservationIgnored private var isCreating = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var escape: Any?
    @ObservationIgnored private var log = GuideLog()
    @ObservationIgnored private var bootingSince: Date?
    @ObservationIgnored private var idleSince: Date?
    /// Since when the step's control cannot be found.
    @ObservationIgnored private var missingSince: Date?

    /// How long a control may be missing before its card goes without it.
    private static let patience: TimeInterval = 0.5

    /// The window that is dark, for the checks.
    var overlay: NSWindow? { spotlight.window }

    /// Starts at Add Server, or at the start of a server that is there already.
    func start(app: AppState, runtime: ServerRuntime) {
        end()
        let server = Self.serverToStart(
            app.servers.map(\.id), selected: app.selectedServerID, status: runtime.status(of:))
        if let server { app.selectServer(server) }
        guide = SetupGuide(serverID: server, isOnline: server.map { runtime.status(of: $0) == "online" } ?? false)
        isRunning = true
        targets.window(of: .window)?.makeKeyAndOrderFront(nil)
        entered(app: app)
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, takesEscape(in: event.window) else { return event }
            end()
            return nil
        }
        loop = Task { [weak self] in
            while !Task.isCancelled, let self, isRunning {
                tick(app: app, runtime: runtime)
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    func end() {
        loop?.cancel()
        loop = nil
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        spotlight.dismiss()
        isCreating = false
        bootingSince = nil
        idleSince = nil
        missingSince = nil
        log = GuideLog()
        isRunning = false
    }

    // MARK: From the sheets that add a server

    func creationBegan() { isCreating = true }

    /// `id` is nil when it was stopped or failed; the form is there again.
    func creationEnded(_ id: String? = nil, jarInstalled: Bool = true) {
        if isRunning, let id { guide.created(id, jarInstalled: jarInstalled) }
        isCreating = false
    }

    /// The selected server, else the first; one that runs only when none can be started.
    nonisolated static func serverToStart(
        _ servers: [String], selected: String?, status: (String) -> String
    ) -> String? {
        let ordered = servers.filter { $0 == selected } + servers.filter { $0 != selected }
        return ordered.first { ServerStatusStyle.canStart(status($0)) } ?? ordered.first
    }

    // MARK: Steps

    private func tick(app: AppState, runtime: ServerRuntime) {
        guide.advance(facts(app: app, runtime: runtime))
        guard !guide.isOver else { return end() }
        // A new server also moves it on, between two looks.
        if guide.step != enteredStep { entered(app: app) }
        light(app: app, runtime: runtime)
    }

    private func facts(app: AppState, runtime: ServerRuntime) -> SetupGuide.Facts {
        var facts = SetupGuide.Facts(sheet: app.activeSheet, isCreating: isCreating)
        guard let id = guide.serverID else { return facts }
        facts.serverExists = app.servers.contains { $0.id == id }
        facts.status = runtime.status(of: id)
        facts.asksEula = runtime.pendingEula?.serverID == id
        facts.asksJava = runtime.pendingJava?.serverID == id
        facts.downloadsJava = runtime.javaDownload?.serverID == id
        if ServerStatusStyle.canStart(facts.status) {
            // What an earlier run wrote does not count.
            log.skip(runtime.logs[id] ?? [])
            bootingSince = nil
        } else {
            bootingSince = bootingSince ?? .now
            facts.logSaysDone = log.saysDone(runtime.logs[id] ?? [])
        }
        let isIdle = bootingSince == nil && !facts.asksEula && !facts.asksJava && !facts.downloadsJava
        idleSince = isIdle ? idleSince ?? .now : nil
        facts.secondsBooting = bootingSince.map { Date.now.timeIntervalSince($0) } ?? 0
        facts.secondsIdle = idleSince.map { Date.now.timeIntervalSince($0) } ?? 0
        return facts
    }

    private func entered(app: AppState) {
        enteredStep = guide.step
        missingSince = nil
        switch guide.step {
        case .add:
            if targets.frame(of: .addServer) == nil { sidebarRequests += 1 }
        case .start:
            // The file browser has a toolbar of its own, without the Start button.
            if !app.route.isServerView || app.route == .files { app.navigate(to: .dashboard) }
        case .manualJar: app.navigate(to: .files)
        case .booting(isSlow: false): app.navigate(to: .console)
        default: break
        }
    }

    // MARK: Light

    private func light(app: AppState, runtime: ServerRuntime) {
        guard let main = targets.window(of: .window), main.isVisible, !main.isMiniaturized,
            // An open panel or an alert on top of a sheet has to be answered first.
            NSApp.modalWindow == nil, main.attachedSheet?.attachedSheet == nil
        else { return spotlight.dismiss() }
        let lit = control(in: main)
        if lit == nil { missingSince = missingSince ?? .now } else { missingSince = nil }
        let isMissing = missingSince.map { Date.now.timeIntervalSince($0) > Self.patience } ?? false
        // It is on its way in: what is there stays until it has arrived.
        if needsControl, lit == nil, !isMissing { return }
        let port = app.servers.first { $0.id == guide.serverID }?.port
        guard
            let card = GuideCardContent(
                step: guide.step, canPressStart: lit != nil, address: ConsoleFilter.address(port: port))
        else { return spotlight.dismiss() }
        // Something else has the window: a sheet the guide did not ask for, such as the palette.
        if !needsSheet, main.attachedSheet != nil { return spotlight.dismiss() }
        let window = lit?.window ?? main
        spotlight.show(
            SpotlightWindow.Scene(
                windows: window === main ? [main.frame] : [window.frame, main.frame], hole: lit?.frame, card: card,
                screen: main.screen?.visibleFrame),
            over: window
        ) { [weak self] in self?.perform($0, app: app, runtime: runtime) }
    }

    private var needsSheet: Bool {
        switch guide.step {
        case .method, .form, .eula, .java: true
        default: false
        }
    }

    private var needsControl: Bool { needsSheet || guide.step == .add || guide.step == .start }

    private func control(in main: NSWindow) -> (frame: CGRect, window: NSWindow)? {
        switch guide.step {
        case .add: targets.frame(of: .addServer).map { ($0, main) }
        case .start: main.toolbarItemFrame("server.start").map { ($0, main) }
        // Everything in these belongs to the step.
        case .method, .form, .eula, .java: main.attachedSheet.map { ($0.frame, $0) }
        default: nil
        }
    }

    private func perform(_ action: GuideCardContent.Action, app: AppState, runtime: ServerRuntime) {
        switch action {
        case .goOn: guide.goOn()
        case .startServer:
            guard let id = guide.serverID else { return }
            Task { await runtime.start(id) }
            return
        case .end: end()
        }
    }

    /// Only while the guide shows something, in the windows it covers, and not while the input
    /// method converts text.
    private func takesEscape(in window: NSWindow?) -> Bool {
        guard spotlight.window != nil, let window, let main = targets.window(of: .window) else { return false }
        return (window === main || window === main.attachedSheet)
            && (window.firstResponder as? NSTextView)?.hasMarkedText() != true
    }
}

/// Finds "Done (" in the lines a start has written, reading each line once.
struct GuideLog {
    private var lastRead = 0
    private var isDone = false

    mutating func skip(_ lines: [ServerRuntime.Entry]) {
        lastRead = lines.last?.id ?? lastRead
        isDone = false
    }

    mutating func saysDone(_ lines: [ServerRuntime.Entry]) -> Bool {
        let new = lines.reversed().prefix { $0.id > lastRead }
        if new.contains(where: { $0.text.contains("Done (") }) { isDone = true }
        lastRead = lines.last?.id ?? lastRead
        return isDone
    }
}
