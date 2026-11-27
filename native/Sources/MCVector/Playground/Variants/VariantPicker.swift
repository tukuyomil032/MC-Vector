// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The candidates of one decision by their short names, with what the
    /// chosen one is under the switch.
    struct VariantPicker<Variant: PlaygroundVariant>: View {
        let label: String
        @Binding var selection: Variant
        var summary: ((Variant) -> String)?

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(label)
                        .font(.callout.weight(.semibold))
                        .frame(width: 96, alignment: .leading)
                    GlassSegmentedPicker(Array(Variant.allCases), selection: $selection, title: \.title)
                        .fixedSize()
                }
                if let summary {
                    Text(summary(selection))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 108)
                        .contentTransition(.opacity)
                        .animation(Motion.standard, value: selection)
                }
            }
        }
    }
#endif
