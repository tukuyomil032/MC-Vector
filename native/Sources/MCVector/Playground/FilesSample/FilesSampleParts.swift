// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// "Inline": the bar stays under the window toolbar, but nothing appears or
    /// disappears; ‹ › ⌃ hold the left edge and search the right edge.
    struct FilesSampleInlineBar: View {
        let items: FilesSampleItems
        @Bindable var state: PlaygroundFilesState

        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    items.navigation.fixedSize()
                    if state.path == .crumbs { FilesSampleCrumbs(state: state) } else { Spacer(minLength: 8) }
                    items.viewSwitch.fixedSize()
                    items.groupMenu.fixedSize()
                    items.newMenu.fixedSize()
                    items.actionMenu.fixedSize()
                    items.trash
                    items.openInFinder
                    items.search
                }
                .labelStyle(.iconOnly)
                .glassButtonStyle()
                .padding(.horizontal, 12)
                .frame(height: 46)
                Divider()
            }
        }
    }

    /// A server folder's rows; the Playground's selection decides which are selected.
    struct FilesSampleList: View {
        @Bindable var state: PlaygroundFilesState

        private struct Row {
            let name: String
            let folder: Bool
            let size: String

            init(_ name: String, folder: Bool = false, _ size: String) {
                self.name = name
                self.folder = folder
                self.size = size
            }
        }

        private static let rows = [
            Row(".paper", folder: true, "2 MB"), Row("cache", folder: true, "58.6 MB"),
            Row("config", folder: true, "13 kB"), Row("libraries", folder: true, "132.1 MB"),
            Row("logs", folder: true, "30 kB"), Row("plugins", folder: true, "36.2 MB"),
            Row("world", folder: true, "6.6 MB"), Row("backup.zip", "640 MB"), Row("bukkit.yml", "1 kB"),
            Row("eula.txt", "10 B"), Row("ops.json", "87 B"), Row("server.jar", "64.5 MB"),
            Row("server.properties", "2 kB"), Row("spigot.yml", "5 kB"),
        ]

        private var selected: Set<String> {
            switch state.selection {
            case .none: []
            case .one: ["server.properties"]
            case .many, .busy: ["config", "bukkit.yml", "spigot.yml"]
            case .zip: ["backup.zip"]
            }
        }

        var body: some View {
            let query = state.query.lowercased()
            let rows = Self.rows.filter {
                (state.showsHidden || !$0.name.hasPrefix("."))
                    && (query.isEmpty || $0.name.lowercased().contains(query))
            }
            List {
                ForEach(rows, id: \.name) { row in
                    HStack {
                        Label {
                            Text(row.name)
                        } icon: {
                            FileIconView(name: row.name, isDirectory: row.folder)
                        }
                        Spacer()
                        Text(row.size).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .listRowBackground(
                        selected.contains(row.name) ? Color.accentColor.opacity(0.35) : Color.clear
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { state.selection = row.name.hasSuffix(".zip") ? .zip : .one }
                }
            }
            .listStyle(.inset)
            .alternatingRowBackgrounds()
        }
    }

    /// The candidate switches, at the bottom of the sample window.
    struct FilesSampleControls: View {
        @Bindable var state: PlaygroundFilesState

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                VariantPicker(label: playgroundText("ツールバー", "Toolbar"), selection: $state.toolbar) { $0.summary }
                if state.toolbar == .own {
                    VariantPicker(label: playgroundText("くっつき", "Melting"), selection: $state.ownMelt) { $0.summary }
                }
                VariantPicker(label: playgroundText("検索", "Search"), selection: $state.search) { $0.summary }
                VariantPicker(label: playgroundText("パス", "Path"), selection: $state.path) { $0.summary }
                VariantPicker(label: "Finder", selection: $state.finderIcon)
                HStack(spacing: 12) {
                    Text(playgroundText("選択", "Selection"))
                        .font(.callout.weight(.semibold))
                        .frame(width: 96, alignment: .leading)
                    Picker(playgroundText("選択", "Selection"), selection: $state.selection) {
                        ForEach(PlaygroundState.Selection.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Toggle(playgroundText("ダーク", "Dark"), isOn: $state.isDark).toggleStyle(.checkbox)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial)
            .overlay(alignment: .top) { Divider() }
        }
    }
#endif
