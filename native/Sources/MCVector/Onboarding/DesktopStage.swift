// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SwiftUI

/// Dims the whole desktop and shows one view over it: a borderless window on every
/// screen, the view on one of them. No full-screen Space is used, so nothing slides.
///
/// The windows only show while the app is active. Switching apps, hiding the app or
/// closing the stage always clears the desktop.
@MainActor
final class DesktopStage {
    private final class StageWindow: NSWindow {
        var isMain = false
        var onEscape: (() -> Void)?
        override var canBecomeKey: Bool { isMain }
        override func cancelOperation(_ sender: Any?) { onEscape?() }
    }

    private var windows: [StageWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var content: AnyView?
    private var edge: AnyView?
    private var screenID: CGDirectDisplayID?
    private weak var previousKeyWindow: NSWindow?
    private var onEscape: (() -> Void)?
    private var light = StageLight()
    /// Set while the stage is on its way out: whatever interrupts it then closes it at once.
    private var onGone: (() -> Void)?

    /// How long the desktop takes to come back.
    nonisolated static let liftDuration = 0.35

    var isPresented: Bool { content != nil }
    /// The window with the view, for captures.
    var stageWindow: NSWindow? { windows.first(where: \.isMain) }
    /// How dark the desktop gets behind the view.
    nonisolated static let dimming = 0.9
    /// Almost black, with a little blue.
    static let dimmingColor = Color(red: 0.008, green: 0.012, blue: 0.05)
    /// Above the menu bar and the Dock, so both are dimmed too.
    nonisolated static let level = NSWindow.Level.statusBar
    /// Captures use the normal level, to stay behind the app someone is working in.
    var level = DesktopStage.level

    /// Shows `view` on `screen` (the main window's screen by default). Escape calls `onEscape`.
    /// `edge` is behind it and reaches the screen's edges, also under the menu bar and the Dock.
    func present(
        on screen: NSScreen? = nil, onEscape: @escaping () -> Void, edge: AnyView? = nil,
        @ViewBuilder view: () -> some View
    ) {
        dismiss()
        let target = screen ?? NSApp.mainWindow?.screen ?? NSScreen.main
        screenID = target?.displayID
        previousKeyWindow = NSApp.keyWindow
        self.onEscape = onEscape
        light = StageLight()
        content = AnyView(view())
        self.edge = edge
        rebuild()
        observe(NSApplication.didResignActiveNotification) { $0.hide() }
        observe(NSApplication.didBecomeActiveNotification) { $0.show() }
        observe(NSApplication.didChangeScreenParametersNotification) { $0.rebuild() }
    }

    func dismiss() {
        guard isPresented else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        content = nil
        edge = nil
        onEscape = nil
        closeWindows()
        // `lift` has given the front back already; the person may have clicked something since.
        if !light.isLifted { previousKeyWindow?.makeKeyAndOrderFront(nil) }
        previousKeyWindow = nil
        let gone = onGone
        onGone = nil
        gone?()
    }

    /// From here on clicks go through, and `dismiss` ends in `onGone`, also when switching apps or
    /// a change of screens cuts the way out short.
    func startLeaving(onGone: @escaping () -> Void) {
        self.onGone = onGone
        onEscape = nil
        for window in windows { window.ignoresMouseEvents = true }
    }

    /// The desktop comes back, with `window` (or the one used before) in front. The view goes with
    /// the dimming unless it has an ending of its own. The caller dismisses the stage afterwards.
    func lift(keepsView: Bool, front window: NSWindow?) {
        (window ?? previousKeyWindow)?.makeKeyAndOrderFront(nil)
        stayInFront()
        withAnimation(.easeInOut(duration: Self.liftDuration)) {
            light.isLifted = true
            light.showsView = keepsView
        }
    }

    /// Captures use the normal level, where a window that opens would cover the stage.
    func stayInFront() {
        for window in windows where window.level == .normal { window.orderFront(nil) }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (DesktopStage) -> Void) {
        observers.append(
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    action(self)
                }
            })
    }

    private func closeWindows() {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
    }

    private func hide() {
        guard onGone == nil else { return dismiss() }
        for window in windows { window.orderOut(nil) }
    }

    private func show() {
        for window in windows where !window.isMain { window.orderFront(nil) }
        stageWindow?.makeKeyAndOrderFront(nil)
    }

    /// One window per screen. When the stage's screen was unplugged, it moves to the main one.
    private func rebuild() {
        guard onGone == nil else { return dismiss() }
        guard let content else { return }
        closeWindows()
        let screens = NSScreen.screens
        let stageIndex = Self.stageIndex(screenIDs: screens.map(\.displayID), wanted: screenID)
        for (index, screen) in screens.enumerated() {
            let window = StageWindow(
                contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isMain = index == stageIndex
            window.onEscape = { [weak self] in self?.onEscape?() }
            window.level = level
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.animationBehavior = .none
            let host = NSHostingView(
                rootView: DesktopStageRoot(
                    light: light, safeArea: screen.stageInsets, content: window.isMain ? content : nil,
                    edge: window.isMain ? edge : nil))
            host.sizingOptions = []
            window.contentView = host
            window.setFrame(screen.frame, display: true)
            windows.append(window)
        }
        if NSApp.isActive { show() }
    }

    /// Which screen gets the view: the wanted one, or the first (the one with the menu bar).
    nonisolated static func stageIndex(screenIDs: [CGDirectDisplayID?], wanted: CGDirectDisplayID?) -> Int {
        guard let wanted else { return 0 }
        return screenIDs.firstIndex(of: wanted) ?? 0
    }
}

/// Whether the desktop is coming back; shared by the windows of every screen.
@MainActor
@Observable
private final class StageLight {
    var isLifted = false
    var showsView = true
}

/// The dimmed desktop, fading in, with the view kept clear of the menu bar and the Dock.
private struct DesktopStageRoot: View {
    let light: StageLight
    let safeArea: EdgeInsets
    let content: AnyView?
    let edge: AnyView?
    @State private var isDimmed = false

    var body: some View {
        ZStack {
            DesktopStage.dimmingColor.opacity(isDimmed && !light.isLifted ? DesktopStage.dimming : 0)
            if let edge { edge.opacity(light.isLifted ? 0 : 1) }
            if let content {
                content.padding(safeArea).opacity(light.showsView ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .onAppear { withAnimation(.easeInOut(duration: 0.5)) { isDimmed = true } }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// What the menu bar, the notch and the Dock take from each edge.
    fileprivate var stageInsets: EdgeInsets {
        EdgeInsets(
            top: frame.maxY - visibleFrame.maxY, leading: visibleFrame.minX - frame.minX,
            bottom: visibleFrame.minY - frame.minY, trailing: frame.maxX - visibleFrame.maxX)
    }
}
