// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The ＋ popover: new folder, new file, import. Looks like the settings ⓘ popover.
struct FilesNewPopover: View {
    let model: FilesModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(.folder) { Task { await model.create(isDirectory: true) } }
            row(.file) { Task { await model.create(isDirectory: false) } }
            Divider().padding(.vertical, 4)
            row(.importFiles) { model.importWithPanel() }
        }
        .padding(6)
        .frame(width: 220)
    }

    /// The popover's rows, in order.
    enum Item: CaseIterable {
        case folder, file, importFiles

        var titleKey: String {
            switch self {
            case .folder: "native.files.newFolder"
            case .file: "native.files.newFile"
            case .importFiles: "native.files.importFiles"
            }
        }

        var symbol: String {
            switch self {
            case .folder: "folder.badge.plus"
            case .file: "doc.badge.plus"
            case .importFiles: "square.and.arrow.down"
            }
        }
    }

    /// A row closes the popover first, then acts (an import panel must not
    /// open under the popover).
    private func row(_ item: Item, action: @escaping () -> Void) -> some View {
        Button {
            close()
            action()
        } label: {
            Label(L10n.t(item.titleKey), systemImage: item.symbol)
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
