// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The plugin browser's search controls in miniature: two rows (switch and
/// count, then source, search and two choices), or one wide search field
/// with the source at its left and Filter at its right.
struct PluginsHeaderThumbnail: View {
    let layout: PluginsHeaderLayout
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            PreviewPalette.window(scheme)
            VStack(alignment: .leading, spacing: 4) {
                switch layout {
                case .rows:
                    HStack(spacing: 3) {
                        pill(width: 22, accent: true)
                        bar(width: 10)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 3) {
                        pill(width: 16, accent: false)
                        capsule.frame(maxWidth: .infinity)
                        pill(width: 9, accent: false)
                        pill(width: 9, accent: false)
                    }
                case .field:
                    HStack(spacing: 3) {
                        pill(width: 22, accent: true)
                        Spacer(minLength: 0)
                        bar(width: 10)
                    }
                    HStack(spacing: 3) {
                        bar(width: 8).foregroundStyle(Color.accentColor.opacity(0.8))
                        Rectangle().fill(.secondary.opacity(0.4)).frame(width: 0.5, height: 6)
                        bar(width: 14)
                        Spacer(minLength: 0)
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 9)
                    .background(PreviewPalette.faint(scheme), in: Capsule())
                }
                cards
            }
            .padding(6)
        }
    }

    private var capsule: some View {
        Capsule().fill(PreviewPalette.faint(scheme)).frame(height: 7)
    }

    private func pill(width: CGFloat, accent: Bool) -> some View {
        Capsule()
            .fill(accent ? AnyShapeStyle(Color.accentColor.opacity(0.75)) : AnyShapeStyle(PreviewPalette.faint(scheme)))
            .frame(width: width, height: 7)
    }

    private func bar(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1).fill(.secondary.opacity(0.5)).frame(width: width, height: 2.5)
    }

    private var cards: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2.5).fill(PreviewPalette.faint(scheme)).frame(height: 14)
            }
        }
        .padding(.top, 2)
    }
}
