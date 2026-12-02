// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Playground side of the Finder-style Files toolbar: it lives in its
    /// own window (a real toolbar); this opens it and offers the same switches.
    struct FinderToolbarSample: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Button(playgroundText("見本の窓を開く", "Open the Sample Window"), systemImage: "macwindow") {
                    openWindow(id: FinderToolbarSampleWindow.windowID)
                }
                .glassButtonStyle(prominent: true)
                Text(
                    playgroundText(
                        "標準と自前を切り替えて比べる。ツールバーを右クリックするとカスタマイズ。窓を狭めると、表示の切り替えが縮んで、入らない分は » に入る。",
                        "Switch Standard and Own to compare. Right-click the toolbar to customize. Narrow the window: the views fold into a menu, then items move into »."
                    )
                )
                .foregroundStyle(.secondary)
                FinderToolbarControls(state: PlaygroundFilesState.shared)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: 820)
            }
            .onAppear { openWindow(id: FinderToolbarSampleWindow.windowID) }
        }
    }
#endif
