// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// Customize Toolbar… for the Files toolbar, laid out like the system's
/// sheet: the items not on the toolbar, the default set, then Restore
/// Defaults and Done. Items are dragged onto the toolbar, which stays live
/// and opens a gap where the drop would land; dragging a button back here
/// takes it off. Groups are made with spaces: take a space out and the two
/// sides join, or drop a button on the middle of another.
struct FilesToolbarEditor: View {
    let layout: ToolbarLayout
    let done: () -> Void
    @State private var isHelpShown = false
    @State private var isPaletteTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.t("native.files.toolbarEditor.dragItems"))
                .font(.headline)
            palette
            Divider()
            Text(L10n.t("native.files.toolbarEditor.dragDefaults"))
                .foregroundStyle(.secondary)
            defaultSet
            Divider()
            HStack(spacing: 10) {
                Button(L10n.t("native.files.toolbarEditor.restoreDefaults")) { layout.reset() }
                    .disabled(layout.isDefault)
                helpButton
                Spacer()
                Button(L10n.t("native.files.toolbarEditor.done"), action: done)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680)
    }

    // MARK: Palette

    /// The items not on the toolbar, then Space. A button dragged here from
    /// the toolbar comes off it.
    private var palette: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8, alignment: .top)], spacing: 16) {
            ForEach(layout.available, id: \.self) { id in
                item(id)
            }
            item(ToolbarLayout.spaceToken)
        }
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .contentShape(Rectangle())
        .onDrop(of: [.utf8PlainText, .plainText], isTargeted: $isPaletteTargeted) { _ in
            let id = GlassBarDrag.shared.id
            GlassDebug.log("editor.palette", "drop id=\(id ?? "nil")")
            GlassBarDrag.shared.end()
            guard let id, layout.tokens.contains(id) else { return false }
            // On the next turn, once the bar has redrawn with the drag over:
            // a button leaving then melts away (GlassKit's glassDissolve).
            Task { @MainActor in layout.remove(id) }
            return true
        }
        .onChange(of: isPaletteTargeted) { _, targeted in
            GlassDebug.log("editor.palette", "targeted=\(targeted)")
        }
    }

    private func item(_ id: String) -> some View {
        VStack(spacing: 6) {
            itemIcon(id)
                .frame(height: 36)
            Text(title(id))
                .font(.caption)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 92)
        }
        .contentShape(Rectangle())
        #if DEBUG
            .glassDebugProbe("palette.\(id)")
        #endif
        .glassBarDraggable(id) {
            if isSpace(id) {
                spaceSample.padding(4)
            } else {
                GlassBarDragPreview(title: title(id)) { FilesToolbarCatalog.icon(id) }
            }
        }
        .help(title(id))
    }

    /// The item as the toolbar draws it: a round piece of glass, or the
    /// space's sample.
    @ViewBuilder
    private func itemIcon(_ id: String) -> some View {
        if isSpace(id) {
            spaceSample
        } else {
            FilesToolbarCatalog.icon(id)
                .font(.system(size: 16))
                .frame(width: 36, height: 36)
                .glassSurface(Circle())
        }
    }

    /// Space in the palette: ←|→ on a round piece of glass, like the other
    /// items (picked in the Playground over Finder's square and ␣).
    private var spaceSample: some View {
        Image(systemName: "arrow.left.and.line.vertical.and.arrow.right")
            .font(.system(size: 15))
            .frame(width: 36, height: 36)
            .glassSurface(Circle())
    }

    private func isSpace(_ id: String) -> Bool { Self.isSpace(id) }

    private func title(_ id: String) -> String { Self.title(id) }

    /// The palette's Space and the flexible space are drawn as spaces.
    nonisolated static func isSpace(_ id: String) -> Bool {
        id == ToolbarLayout.spaceToken || id == ToolbarLayout.flexToken
    }

    nonisolated static func title(_ id: String) -> String {
        switch id {
        case ToolbarLayout.spaceToken: L10n.t("native.files.toolbarSpace")
        case ToolbarLayout.flexToken: L10n.t("native.files.toolbarFlexibleSpace")
        default: FilesToolbarCatalog.title(id)
        }
    }

    // MARK: Default set

    /// This toolbar's default set, drawn like the toolbar: one piece of glass
    /// per group. Dragged onto the toolbar, it puts the set back.
    private var defaultSet: some View {
        HStack(spacing: GlassTuning.groupGap) {
            ForEach(Array(ToolbarLayout.groups(of: layout.defaults).enumerated()), id: \.offset) { _, group in
                HStack(spacing: 0) {
                    ForEach(group, id: \.self) { id in
                        if id == ToolbarLayout.flexToken {
                            Color.clear.frame(width: 24, height: 30)
                        } else {
                            FilesToolbarCatalog.icon(id)
                                .font(.system(size: 13))
                                .frame(width: 28, height: 30)
                        }
                    }
                }
                .padding(.horizontal, group.count > 1 ? 3 : 0)
                .frame(minWidth: 30)
                .glassSurface(Capsule())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        #if DEBUG
            .glassDebugProbe("palette.defaults")
        #endif
        .glassBarDraggable(ToolbarLayout.defaultSetToken) {
            Text(L10n.t("native.files.toolbarEditor.restoreDefaults"))
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
        }
    }

    // MARK: Help

    /// How groups are made, out of the way until asked for.
    private var helpButton: some View {
        Button {
            isHelpShown.toggle()
        } label: {
            Image(systemName: "questionmark")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .help(L10n.t("native.files.toolbarEditor.groups"))
        .popover(isPresented: $isHelpShown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t("native.files.toolbarEditor.groups")).font(.headline)
                Text(L10n.t("native.files.toolbarEditor.removeSpace"))
                Text(L10n.t("native.files.toolbarEditor.addSpace"))
                Text(L10n.t("native.files.toolbarEditor.stack"))
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 300, alignment: .leading)
            .padding(14)
        }
    }
}
