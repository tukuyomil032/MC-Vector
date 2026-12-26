// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Playground side of the Files sample: it lives in its own window (a
    /// real toolbar), which this opens.
    struct FilesWindowSample: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Button(playgroundText("見本のウィンドウを開く", "Open the Sample Window"), systemImage: "macwindow") {
                    openWindow(id: FilesSampleWindow.windowID)
                }
                .glassButtonStyle(prominent: true)
                Text(
                    playgroundText(
                        "FilesKit に、このアプリのアイコン、情報、書式チェック、» のメニューを足したものです。部品そのものの見本は FilesKit の Playground にあります。",
                        "FilesKit with what this app adds: icons, facts, Check Format and the » menu. The parts themselves are in FilesKit's Playground."
                    )
                )
                .foregroundStyle(.secondary)
            }
            .onAppear { openWindow(id: FilesSampleWindow.windowID) }
        }
    }
#endif
