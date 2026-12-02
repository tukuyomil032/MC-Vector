// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Keyboard shortcuts for the Files actions that have no menu item, on buttons
/// nobody sees, so they work whichever buttons the toolbar shows. Back,
/// Forward, Enclosing Folder, the views and hidden files are in the View and
/// Go menus (FilesCommands) instead, so no key is registered twice.
struct FilesShortcuts: View {
    let model: FilesModel

    var body: some View {
        ZStack {
            shortcut("d", .command) { Task { await model.duplicate(model.selection) } }
            shortcut(.delete, .command) { Task { await model.trash(model.selection) } }
            shortcut("f", .command) { model.isFiltering = true }
            shortcut("c", [.command, .option]) { model.copyPaths(model.selection) }
            shortcut("r", .command) { Task { await model.reload() } }
            shortcut("y", .command) { FilesQuickLook.shared.toggle(model) }
            shortcut("i", .command) { model.showInfo() }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers, _ action: @escaping () -> Void)
        -> some View
    {
        Button("", action: action).keyboardShortcut(key, modifiers: modifiers)
    }
}
