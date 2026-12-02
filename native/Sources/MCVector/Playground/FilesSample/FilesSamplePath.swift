// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import SwiftUI

    /// The server name and the folders down to the current one.
    @MainActor
    private func pathSegments(_ state: PlaygroundFilesState) -> [(name: String, depth: Int)] {
        [("test", 0)] + state.folder.enumerated().map { ($0.element, $0.offset + 1) }
    }

    /// "Crumbs": today's breadcrumb on one line. When it does not fit, the
    /// middle folders collapse into "…" instead of wrapping.
    struct FilesSampleCrumbs: View {
        @Bindable var state: PlaygroundFilesState

        var body: some View {
            let segments = pathSegments(state)
            ViewThatFits(in: .horizontal) {
                crumbs(segments)
                ForEach((1...max(1, segments.count - 2)).reversed(), id: \.self) { kept in
                    crumbs([segments[0]] + [("…", -1)] + segments.suffix(kept))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func crumbs(_ segments: [(name: String, depth: Int)]) -> some View {
            HStack(spacing: 4) {
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    let isLast = index == segments.count - 1
                    Button(segment.name) {
                        if segment.depth >= 0 { state.folder = Array(state.folder.prefix(segment.depth)) }
                    }
                    .buttonStyle(.plain)
                    .fontWeight(isLast ? .semibold : .regular)
                    .foregroundStyle(isLast ? .primary : .secondary)
                    .disabled(segment.depth < 0)
                    .lineLimit(1)
                    .fixedSize()
                }
                Image(systemName: "star").foregroundStyle(.secondary).padding(.leading, 6)
            }
        }
    }

    /// "Path Bar": Finder's small path under the list, with select all and ☆.
    struct FilesSamplePathBar: View {
        @Bindable var state: PlaygroundFilesState
        @State private var allSelected = false

        var body: some View {
            let segments = pathSegments(state)
            HStack(spacing: 4) {
                Toggle(playgroundText("すべて選択", "Select All"), isOn: $allSelected)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(playgroundText("すべて選択", "Select All"))
                    .padding(.trailing, 6)
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        state.folder = Array(state.folder.prefix(segment.depth))
                    } label: {
                        Label(segment.name, systemImage: index == 0 ? "server.rack" : "folder.fill")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    // The current folder keeps its full name; the others shrink first.
                    .layoutPriority(index == segments.count - 1 ? 1 : 0)
                }
                Spacer(minLength: 8)
                Button(playgroundText("よく使う項目に追加", "Add to Favorites"), systemImage: "star") {}
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help(playgroundText("よく使う項目に追加", "Add to Favorites"))
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    /// "Title Menu": the folder name as the title; clicking it lists the
    /// enclosing folders, like ⌘-clicking a Finder window's title.
    struct FilesSampleTitleMenu: View {
        @Bindable var state: PlaygroundFilesState

        var body: some View {
            Menu {
                ForEach(pathSegments(state).dropLast().reversed(), id: \.depth) { segment in
                    Button(segment.name, systemImage: segment.depth == 0 ? "server.rack" : "folder") {
                        state.folder = Array(state.folder.prefix(segment.depth))
                    }
                }
            } label: {
                Text(state.folder.last ?? "test").font(.headline)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(playgroundText("上の階層", "Enclosing folders"))
        }
    }
#endif
