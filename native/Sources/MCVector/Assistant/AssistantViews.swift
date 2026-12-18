// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// The assistant's own window (see `AssistantPresentation`).
struct AssistantWindow: View {
    static let windowID = "assistant"

    @Environment(AssistantPresentation.self) private var assistant

    var body: some View {
        AssistantContent(isWindow: true)
            .frame(minWidth: 680, minHeight: 520)
            .onDisappear { assistant.windowClosed() }
    }
}

/// What the panel and the window both show: the selected server's conversation, with the
/// button that moves it to the other place in its own part of the toolbar. Giving the panel a
/// toolbar item of its own also keeps the content's toolbar (the Files bar) over the content.
struct AssistantContent: View {
    /// Where this copy is shown. Taken from the host, not from `assistant.placement`: while
    /// the panel closes after a switch to the window, its content still draws with the new
    /// placement, and a toolbar item from the panel joined the main window's toolbar in the
    /// middle of its layout, which crashed AppKit (NSToolbarItemViewer).
    let isWindow: Bool

    @Environment(AppState.self) private var app
    @Environment(AssistantPresentation.self) private var assistant
    /// The window's history sidebar, shown or folded away; kept across launches.
    @AppStorage("assistant.historySidebar") private var showsSidebar = true

    var body: some View {
        let serverID = app.selectedServer?.id
        let host = AssistantConversationHost(serverID: serverID)
        if !isWindow {
            // The panel's own toolbar items give the panel its own part of the window
            // toolbar, so the content's items (the Files bar) stop at the panel's edge
            // instead of running over it (WWDC23 "Inspectors in SwiftUI").
            if #available(macOS 26, *) {
                host.toolbar {
                    ToolbarSpacer(.flexible)
                    ToolbarItemGroup(placement: .automatic) { panelItems(serverID: serverID) }
                }
            } else {
                host.toolbar {
                    ToolbarItemGroup(placement: .automatic) { panelItems(serverID: serverID) }
                }
            }
        } else {
            HStack(spacing: 0) {
                if showsSidebar {
                    AssistantHistoryList(serverID: serverID)
                        .frame(width: 250)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider()
                }
                host
            }
            .toolbar {
                ToolbarItem(placement: .navigation) { sidebarButton }
                ToolbarItemGroup(placement: .primaryAction) {
                    AssistantNewConversationButton(serverID: serverID)
                    switchButton
                }
            }
        }
    }

    /// The inspector keeps its content's toolbar items in the window while it is closed,
    /// so they are only given while the panel shows.
    @ViewBuilder
    private func panelItems(serverID: String?) -> some View {
        if assistant.showsPanel {
            AssistantHistoryButton(serverID: serverID)
            AssistantNewConversationButton(serverID: serverID)
            switchButton
        }
    }

    /// Folds the window's history sidebar away or brings it back.
    private var sidebarButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.28)) { showsSidebar.toggle() }
        } label: {
            Label(L10n.t(Self.sidebarTitleKey(showing: showsSidebar)), systemImage: "sidebar.left")
        }
        .help(L10n.t(Self.sidebarTitleKey(showing: showsSidebar)))
    }

    nonisolated static func sidebarTitleKey(showing: Bool) -> String {
        showing ? "native.assistant.history.hideSidebar" : "native.assistant.history.showSidebar"
    }

    /// Moves the assistant to the other place for now; pressing it again puts it back.
    private var switchButton: some View {
        let target = assistant.placement.other
        return Button {
            assistant.switchPlacement()
        } label: {
            Label(L10n.t(Self.switchTitleKey(to: target)), systemImage: Self.switchSymbol(to: target))
        }
        .help(L10n.t(Self.switchTitleKey(to: target)))
    }

    /// "Open in a window" from the panel, "Back to the panel" from the window.
    nonisolated static func switchTitleKey(to target: AssistantPlacement) -> String {
        target == .window ? "native.assistant.toWindow" : "native.assistant.toPanel"
    }

    nonisolated static func switchSymbol(to target: AssistantPlacement) -> String {
        target == .window ? "macwindow.on.rectangle" : "sidebar.right"
    }
}

extension View {
    /// The right-hand assistant panel of the main window, and the window it switches to.
    func assistantPanel(isEnabled: Bool = true) -> some View {
        modifier(AssistantPanelModifier(isEnabled: isEnabled))
    }
}

private struct AssistantPanelModifier: ViewModifier {
    let isEnabled: Bool

    @Environment(AssistantPresentation.self) private var assistant
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .inspector(
                    isPresented: Binding(
                        get: { assistant.showsPanel },
                        // The inspector's own close (dragging it shut) closes the assistant.
                        set: { if !$0 && assistant.showsPanel { assistant.toggleOpen() } }
                    )
                ) {
                    AssistantContent(isWindow: false)
                        .inspectorColumnWidth(min: 360, ideal: 440, max: 720)
                }
                .onChange(of: assistant.showsWindow, initial: true) { _, shows in
                    if shows {
                        openWindow(id: AssistantWindow.windowID)
                    } else {
                        dismissWindow(id: AssistantWindow.windowID)
                    }
                }
        } else {
            content
        }
    }
}
