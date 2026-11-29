// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MCVectorCore
import SwiftUI

extension FilesModel {
    /// The entries' files on disk, for sharing; the ones that cannot be
    /// resolved are left out.
    func fileURLs(_ names: Set<String>) -> [URL] {
        names.sorted().compactMap { name in
            try? CoreClient.fileEntryURL(serverID: serverID, relative: relative(name))
        }
    }
}

/// Shows the macOS share picker under the view it sits behind each time
/// `trigger` changes (the toolbar's Share button, whose action has no view
/// to anchor the picker to).
struct SharePickerAnchor: NSViewRepresentable {
    let trigger: Int
    let items: () -> [URL]

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard context.coordinator.shown != trigger else { return }
        let first = context.coordinator.shown == nil
        context.coordinator.shown = trigger
        // The first update is the button appearing, not a press.
        guard !first else { return }
        let urls = items()
        guard !urls.isEmpty, view.window != nil else { return }
        NSSharingServicePicker(items: urls).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var shown: Int?
    }
}
