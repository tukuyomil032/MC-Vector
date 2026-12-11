// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability and localized assistant labels; the conversation column of ChatView (timeline, chat box,
// jump button, top veil) without its side panels, terminal, Git status or chrome row; plus
// JumpToLatestButton and WindowLiveResize moved here. Not the original Droppy Code.

import AIAssistantCore
import AppKit
import SwiftUI

/// One conversation: the timeline with the chat box under it. A host app places it in a
/// panel or a window and supplies `AssistantModel` through the environment.
@available(macOS 26, *)
public struct AssistantChatView: View {
    @Environment(AppModel.self) private var model
    @Bindable var runtime: ThreadRuntime
    /// The server folder the assistant works in; `@` mentions list its files.
    let serverRoot: String
    let serverName: String

    @State private var liveResize = WindowLiveResize()
    @State private var scrollChrome = ChromeScrollModel()
    @State private var scrollState = TimelineScrollState()
    /// Full column height. The timeline rail centres in this, so composer and queue
    /// growth never shifts it.
    @State private var columnHeight: CGFloat = 0
    @State private var paneWidth: CGFloat = 0
    @State private var composerAreaHeight: CGFloat = 0

    public init(runtime: ChatRuntime, serverRoot: String, serverName: String) {
        self.runtime = runtime
        self.serverRoot = serverRoot
        self.serverName = serverName
    }

    public var body: some View {
        let thread = model.thread(runtime.threadID)
        VStack(spacing: 0) {
            ThreadTimeline(
                runtime: runtime,
                scrollChrome: scrollChrome,
                scrollState: scrollState,
                projectName: serverName,
                workingDirectory: serverRoot,
                supportsRewind: thread?.provider.supportsRewind ?? false,
                columnHeight: columnHeight,
                // The rail floats over the column's gutter, so a narrow panel drops it.
                showsMinimap: paneWidth >= 900
            )
            .equatable()
            .id(runtime.threadID)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ComposerArea(runtime: runtime, workingDirectory: serverRoot)
                    .overlay(alignment: .top) {
                        JumpToLatestButton(scrollState: scrollState)
                    }
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height.rounded() }) {
                        if composerAreaHeight != $0 { composerAreaHeight = $0 }
                    }
                    .onChange(of: composerAreaHeight) { oldValue, newValue in
                        // The area growing (a queued follow-up, an approval card arriving)
                        // pulls the timeline's end along for a reader who is at it.
                        guard newValue > oldValue + 0.5, !liveResize.isActive, oldValue > 0 else { return }
                        scrollState.noteComposerAreaGrowth()
                    }
            }
            .overlay(alignment: .top) {
                PaneTopVeil(model: scrollChrome)
            }
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            if columnHeight != size.height { columnHeight = size.height }
            if paneWidth != size.width { paneWidth = size.width }
        }
        .environment(liveResize)
        .background(WindowLiveResizeObserver(liveResize: liveResize))
    }
}

/// The "jump to latest" button floating above the chat box while the reader is scrolled up.
@available(macOS 26, *)
struct JumpToLatestButton: View {
    let scrollState: TimelineScrollState

    var body: some View {
        if scrollState.showsJumpButton {
            ChromeCircleButton(symbol: "arrow.down", help: t("native.assistant.chat.jumpToLatest", "Jump to latest")) {
                scrollState.jumpToLatest()
            }
            .padding(.bottom, 10)
            .frame(height: 0, alignment: .bottom)
            .transition(
                .asymmetric(
                    insertion: .scale(scale: 0.6).combined(with: .opacity).combined(with: .offset(y: 10)),
                    removal: .scale(scale: 0.85).combined(with: .opacity).combined(with: .offset(y: 6))
                )
            )
        }
    }
}

/// Whether the window is being dragged to a new size right now. Views read it from the
/// environment to hold their settle animations and heavier layout work until the drag ends.
@available(macOS 26, *)
@MainActor @Observable
public final class WindowLiveResize {
    public private(set) var isActive = false
    /// A pane being dragged to a new size; the kit has none, kept for the timeline's reads.
    public var isPaneResizing = false
    public var isReshaping: Bool { isActive || isPaneResizing }

    private var observedWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []

    public init() {}

    /// Follows `window`'s live resizes; the chat view calls it once it is on screen.
    public func observe(_ window: NSWindow) {
        guard window !== observedWindow else { return }
        observedWindow = window
        let center = NotificationCenter.default
        observers.forEach(center.removeObserver)
        observers = [
            center.addObserver(forName: NSWindow.willStartLiveResizeNotification, object: window, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.isActive = true }
            },
            center.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.isActive = false }
            },
        ]
    }
}

/// Finds the hosting window and hands it to `WindowLiveResize`.
@available(macOS 26, *)
private struct WindowLiveResizeObserver: NSViewRepresentable {
    let liveResize: WindowLiveResize

    func makeNSView(context: Context) -> NSView { WindowProbe(liveResize: liveResize) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowProbe: NSView {
        let liveResize: WindowLiveResize
        init(liveResize: WindowLiveResize) {
            self.liveResize = liveResize
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { MainActor.assumeIsolated { liveResize.observe(window) } }
        }
    }
}

// Compatibility names retained within the UI module.
typealias AppModel = AssistantModel
typealias AppSettings = AssistantSettings
typealias ThreadRuntime = ChatRuntime
