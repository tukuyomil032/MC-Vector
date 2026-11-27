// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The ⌘K candidates: the same results list (CommandPaletteList, the app's
    /// own) inside four different frames.
    struct PaletteSample: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                VariantPicker(label: playgroundText("見た目", "Look"), selection: $state.palette) { $0.summary }
                Button(playgroundText("開く", "Open"), systemImage: "command") { state.isPaletteOpen = true }
                    .glassButtonStyle(prominent: true)
                    .keyboardShortcut("k", modifiers: .command)
                Text(playgroundText("⌘K でも開く。↑↓ で選んで ⏎、Esc で閉じる", "⌘K opens it too. ↑↓ and ⏎ to run, Esc to close"))
                    .foregroundStyle(.secondary)
            }
        }

        /// Views, server actions and servers, as the app lists them; running one
        /// only closes the palette here.
        static var items: [CommandPaletteItem] {
            let navigate = L10n.t("commandPalette.navigate")
            var items = (AppRoute.serverViews + [.proxy]).map { route in
                CommandPaletteItem(
                    id: "nav-\(route.rawValue)", title: L10n.t(route.labelKey), symbol: route.symbol, group: navigate,
                    keywords: route.rawValue
                ) {}
            }
            items.append(
                CommandPaletteItem(
                    id: "settings", title: L10n.t("nav.settings"), symbol: "gearshape", group: navigate,
                    shortcut: "⌘,"
                ) {})
            let actions = L10n.t("commandPalette.serverActions")
            items += [
                CommandPaletteItem(
                    id: "stop", title: L10n.t("server.actions.stop"), symbol: "stop.fill", group: actions,
                    detail: "test-server"
                ) {},
                CommandPaletteItem(
                    id: "restart", title: L10n.t("server.actions.restart"), symbol: "arrow.clockwise",
                    group: actions, detail: "test-server"
                ) {},
            ]
            let servers = L10n.t("commandPalette.servers")
            items.append(
                CommandPaletteItem(id: "add", title: L10n.t("nav.addServer"), symbol: "plus", group: servers) {})
            items += [("test-server", Color.green, "Paper 26.2"), ("test", Color.gray, "Paper 26.2")].map {
                CommandPaletteItem(
                    id: "server-\($0.0)", title: $0.0, symbol: "circle.fill", tint: $0.1, group: servers,
                    detail: $0.2
                ) {}
            }
            return items
        }
    }

    /// Draws the open palette over the whole Playground detail, in the chosen look.
    struct PaletteOverlay: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            if state.isPaletteOpen, state.palette != .sheet {
                ZStack(alignment: state.palette == .spotlight ? .top : .center) {
                    Color.black.opacity(dim)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { close() }
                    card
                        .padding(.top, state.palette == .spotlight ? 70 : 0)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                .transition(.opacity)
            }
        }

        private var dim: Double {
            switch state.palette {
            case .tauri: 0.35
            case .raycast: 0.2
            case .spotlight, .sheet: 0.001
            }
        }

        @ViewBuilder private var card: some View {
            switch state.palette {
            case .tauri:
                CommandPaletteList(items: PaletteSample.items, close: close)
                    .frame(width: 560, height: 420)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
            case .spotlight:
                CommandPaletteList(items: PaletteSample.items, showsResultsOnlyWhenTyping: true, close: close)
                    .frame(width: 640)
                    .frame(maxHeight: 440)
                    .fixedSize(horizontal: false, vertical: true)
                    .glassSurface(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            case .raycast:
                CommandPaletteList(items: PaletteSample.items, showsDetail: true, close: close)
                    .frame(width: 780, height: 480)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
            case .sheet:
                EmptyView()
            }
        }

        private func close() {
            withAnimation(Motion.snappy) { state.isPaletteOpen = false }
        }
    }
#endif
