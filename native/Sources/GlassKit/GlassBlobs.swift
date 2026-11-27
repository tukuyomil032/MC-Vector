// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// A list of rectangles SwiftUI can animate: every corner moves on its own
/// spring, so pieces slide, grow, melt and tear in one animation.
public struct BlobRects: VectorArithmetic, Sendable {
    /// x, y, width, height for each rectangle, in order.
    var values: [CGFloat]

    public init(_ rects: [CGRect]) {
        values = rects.flatMap { [$0.minX, $0.minY, $0.width, $0.height] }
    }

    init(values: [CGFloat]) { self.values = values }

    public var rects: [CGRect] {
        stride(from: 0, to: values.count - 3, by: 4).map {
            CGRect(x: values[$0], y: values[$0 + 1], width: values[$0 + 2], height: values[$0 + 3])
        }
    }

    public static var zero: BlobRects { BlobRects(values: []) }

    private static func combine(_ lhs: BlobRects, _ rhs: BlobRects, _ op: (CGFloat, CGFloat) -> CGFloat) -> BlobRects {
        let count = max(lhs.values.count, rhs.values.count)
        return BlobRects(
            values: (0..<count).map {
                op($0 < lhs.values.count ? lhs.values[$0] : 0, $0 < rhs.values.count ? rhs.values[$0] : 0)
            })
    }

    public static func + (lhs: BlobRects, rhs: BlobRects) -> BlobRects { combine(lhs, rhs, +) }
    public static func - (lhs: BlobRects, rhs: BlobRects) -> BlobRects { combine(lhs, rhs, -) }

    public mutating func scale(by rhs: Double) {
        values = values.map { $0 * CGFloat(rhs) }
    }

    public var magnitudeSquared: Double {
        values.reduce(0) { $0 + Double($1 * $1) }
    }
}

/// Capsules melted into one shape: they are drawn, blurred, then cut at half
/// opacity, so neighbors closer than about `meltRadius` grow a neck between
/// them and tear apart as they move away (the metaball technique). Used as the
/// mask of a glass surface.
struct GlassBlobMask: View, @MainActor Animatable {
    var rects: BlobRects
    var meltRadius: CGFloat = GlassTuning.meltRadius
    /// Draws only the rim of the shape (for the light along the edge).
    var rimOnly = false

    var animatableData: BlobRects {
        get { rects }
        set { rects = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            context.addFilter(.alphaThreshold(min: 0.5, max: rimOnly ? 0.56 : 1, color: .white))
            context.addFilter(.blur(radius: meltRadius))
            context.drawLayer { layer in
                for rect in rects.rects where rect.width > 0.5 && rect.height > 0.5 {
                    let radius = min(rect.width, rect.height) / 2
                    layer.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(.white))
                }
            }
        }
    }
}
