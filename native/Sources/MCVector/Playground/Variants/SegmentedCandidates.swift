// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import SwiftUI

    /// The system segmented control in this window's toolbar, where macOS draws it in Liquid
    /// Glass (the app puts its switches there; in content the system control draws an accent
    /// fill and separators, so content uses GlassKit's strip).
    struct SegmentedCandidates: View {
        let sources: [String]
        @Binding var source: String
        let sourceTitle: (String) -> String

        var body: some View {
            Text(
                playgroundText(
                    "ツールバーでは OS 標準の切り替え（このウインドウの右上）",
                    "In a toolbar: the system control (top right of this window)")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Picker(selection: $source) {
                        ForEach(sources, id: \.self) { Text(sourceTitle($0)).tag($0) }
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
        }
    }
#endif
