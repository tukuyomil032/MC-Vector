// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Playground side of the Files toolbar candidates: they live in their
    /// own window (a real toolbar); this opens it and offers the same switches.
    struct FilesWindowSample: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Button(playgroundText("見本の窓を開く", "Open the Sample Window"), systemImage: "macwindow") {
                    openWindow(id: FilesSampleWindow.windowID)
                }
                .glassButtonStyle(prominent: true)
                Text(
                    playgroundText(
                        "ツールバーを右クリックして「ツールバーをカスタマイズ…」も試せる。窓を狭めると、入りきらない項目は » に入る。",
                        "Right-click the toolbar to try Customize Toolbar…. Narrow the window to see items move into »."
                    )
                )
                .foregroundStyle(.secondary)
                FilesSampleControls(state: PlaygroundFilesState.shared)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: 820)
            }
            .onAppear { openWindow(id: FilesSampleWindow.windowID) }
        }
    }
#endif
