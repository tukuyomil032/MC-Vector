// SPDX-License-Identifier: GPL-3.0-or-later

import Aurora

/// The light's colors on the way through the tour: gray on the first page, Apple Intelligence's
/// on the last.
enum TourGlowPalette {
    /// How far the tour has come, 0 to 1, counted in the pages that are really shown.
    static func progress(of page: TourPage, hasAI: Bool) -> Double {
        let pages = TourPage.shown(hasAI: hasAI)
        // The models page may have just left the list: it then counts as the one before it.
        let index = pages.firstIndex(of: page) ?? pages.firstIndex(of: .providers) ?? 0
        return Double(index) / Double(max(pages.count - 1, 1))
    }

    static func palette(at progress: Double) -> AuroraGlow.Palette {
        let (gray, color) = (AuroraGlow.Palette.monochrome, AuroraGlow.Palette.appleIntelligence)
        let share = Float(min(max(progress, 0), 1))
        let mix = { (from: SIMD3<Float>, to: SIMD3<Float>) in from * (1 - share) + to * share }
        return AuroraGlow.Palette(
            base: mix(gray.base, color.base), anchors: zip(gray.anchors, color.anchors).map(mix))
    }
}
