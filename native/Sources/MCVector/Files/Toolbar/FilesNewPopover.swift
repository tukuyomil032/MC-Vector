// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The ＋ popover: new folder, new file, import. Looks like the settings ⓘ popover.
struct FilesNewPopover: View {
    let model: FilesModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("native.files.newFolder", "folder.badge.plus") { Task { await model.create(isDirectory: true) } }
            row("native.files.newFile", "doc.badge.plus") { Task { await model.create(isDirectory: false) } }
            Divider().padding(.vertical, 4)
            row("native.files.importFiles", "square.and.arrow.down") { model.importWithPanel() }
        }
        .padding(6)
        .frame(width: 220)
    }

    private func row(_ key: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            close()
            action()
        } label: {
            Label(L10n.t(key), systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(FilesPopoverRowStyle())
    }
}

/// A plain row that highlights under the pointer, like a menu item.
private struct FilesPopoverRowStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering || configuration.isPressed ? Color.accentColor.opacity(0.18) : .clear)
            )
            .onHover { isHovering = $0 }
    }
}
