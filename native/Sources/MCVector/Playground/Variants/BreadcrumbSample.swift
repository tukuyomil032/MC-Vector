// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Files breadcrumb as GlassBreadcrumbBar (Glass or Plain), over a
    /// few folders and files: open folders to see crumbs push in, click a
    /// crumb to see them drawn back, drag a file onto a crumb or a folder to
    /// see it swell or dent.
    struct BreadcrumbSample: View {
        @Bindable var state: PlaygroundState
        @State private var folder: [String] = ["plugins"]
        @State private var targetedTile: String?
        @State private var moved: String?

        private static let tiles: [(name: String, isFolder: Bool)] = [
            ("world", true), ("config", true), ("logs", true), ("server.properties", false),
            ("ops.json", false), ("banner.png", false),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                VariantPicker(label: playgroundText("見た目", "Look"), selection: $state.crumbLook) { $0.summary }
                Toggle(playgroundText("ドロップ先がへこむ", "Folders dent under a drag"), isOn: $state.dropDent)
                HStack(spacing: 10) {
                    Button(playgroundText("3つ深く", "3 deeper"), systemImage: "arrow.down.right") {
                        folder += ["world", "region", "backup"]
                    }
                    .glassButtonStyle()
                    Button(playgroundText("一番上へ", "To the top"), systemImage: "arrow.up.left") { folder = [] }
                        .glassButtonStyle()
                    Button(playgroundText("自動で動かす", "Autoplay"), systemImage: "play.fill") {
                        state.autoplayRun += 1
                    }
                    .glassButtonStyle()
                }
                VStack(spacing: 0) {
                    tileGrid
                    GlassBreadcrumbBar(
                        path: ["test"] + folder, look: state.crumbLook.look,
                        open: { folder = Array(folder.prefix($0)) },
                        drop: { depth, items in
                            moved = "\(items.joined(separator: ", ")) → \((["test"] + folder)[depth])"
                            GlassDebug.log("crumbs", "drop on crumb \(depth) items=\(items)")
                            return true
                        },
                        label: { depth, title in
                            Label(title, systemImage: depth == 0 ? "server.rack" : "folder.fill")
                        }
                    )
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .global)
                    } action: {
                        PlaygroundWindow.segmentedFrames["crumbs"] = $0
                    }
                }
                .frame(maxWidth: 560)
                .background(.background, in: RoundedRectangle(cornerRadius: 10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(moved.map { playgroundText("移動：\($0)", "Moved: \($0)") } ?? " ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                for step in 0..<(state.autoplayRepeats * 4) where !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.3))
                    switch step % 4 {
                    case 0: folder += ["world", "region"]
                    case 1: folder += ["backup"]
                    case 2: folder = Array(folder.prefix(1))
                    default: folder = ["config"]
                    }
                }
            }
        }

        private var tileGrid: some View {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Self.tiles, id: \.name) { tile in
                    VStack(spacing: 4) {
                        Image(systemName: tile.isFolder ? "folder.fill" : "doc.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(tile.isFolder ? Color.accentColor : .secondary)
                        Text(tile.name).font(.caption).lineLimit(1).truncationMode(.middle)
                    }
                    .frame(width: 72)
                    .glassDropDent(isTargeted: state.dropDent && targetedTile == tile.name)
                    .onTapGesture(count: 2) { if tile.isFolder { folder.append(tile.name) } }
                    .draggable(tile.name)
                    .dropDestination(for: String.self) { items, _ in
                        guard tile.isFolder else { return false }
                        moved = "\(items.joined(separator: ", ")) → \(tile.name)"
                        GlassDebug.log("crumbs", "drop on tile \(tile.name) items=\(items)")
                        return true
                    } isTargeted: { over in
                        GlassDebug.log("crumbs", "tile \(tile.name) targeted=\(over)")
                        if over, tile.isFolder {
                            targetedTile = tile.name
                        } else if targetedTile == tile.name {
                            targetedTile = nil
                        }
                    }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .global)
                    } action: {
                        // Where the dent and crumb drag captures press and drop.
                        PlaygroundWindow.segmentedFrames["tile-\(tile.name)"] = $0
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
#endif
