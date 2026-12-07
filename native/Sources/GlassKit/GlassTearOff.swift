// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// A field on a capsule of glass with a small round piece that tears off it:
/// while `isTorn`, the piece pulls out of the field's trailing end, stretches
/// a neck and snaps free to float just above; when it goes back it melts into
/// the field again (iOS 26 glass pulling a button out of a bar). While
/// `isSwollen` (a focused field), the field's glass grows a few points, as a
/// held piece does, without moving its contents.
///
/// The field's contents and the piece's contents come without glass; this
/// draws the glass for both. `glassMeltStyle` picks who melts them: the
/// system (GlassEffectContainer, macOS 26) or GlassKit's metaball mask.
public struct GlassTearOff<Field: View, Piece: View>: View {
    let isTorn: Bool
    let isSwollen: Bool
    let pieceSize: CGFloat
    let field: Field
    let piece: Piece

    @Environment(\.glassMeltStyle) private var meltStyle
    @Environment(\.glassAppearance) private var appearance
    @Environment(\.glassHaptics) private var haptics
    @State private var fieldSize = CGSize.zero
    @Namespace private var namespace

    public init(
        isTorn: Bool, isSwollen: Bool = false, pieceSize: CGFloat = GlassTuning.toolbarHeight,
        @ViewBuilder field: () -> Field, @ViewBuilder piece: () -> Piece
    ) {
        self.isTorn = isTorn
        self.isSwollen = isSwollen
        self.pieceSize = pieceSize
        self.field = field()
        self.piece = piece()
    }

    private var layout: GlassTearOffLayout {
        GlassTearOffLayout(field: fieldSize, piece: pieceSize, isSwollen: isSwollen)
    }

    public var body: some View {
        GlassMotionReader { motion in
            Group {
                if meltStyle == .system, appearance.usesLiquidGlass {
                    systemBody
                } else {
                    customBody
                }
            }
            .animation(motion.liquid, value: isTorn)
            .animation(motion.press, value: isSwollen)
            .onChange(of: isTorn) { _, torn in
                GlassDebug.log("tearOff", "torn=\(torn) style=\(meltStyle.rawValue)")
                GlassHaptics.tap(torn ? "tearOff" : "meltBack", enabled: haptics)
            }
        }
    }

    private var sizedField: some View {
        field.onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            fieldSize = $0
        }
    }

    // MARK: System

    /// Apple's melting: the piece is its own glass in the field's container,
    /// so it morphs out of the field's glass as it appears.
    private var systemBody: some View {
        let swell = layout.swell
        return GlassGroup(spacing: GlassTuning.meltRadius * 2) {
            sizedField
                .padding(swell)
                .glassSurface(Capsule(), interactive: true)
                .glassIdentity("field", in: namespace)
                .padding(-swell)
                .overlay(alignment: .topLeading) {
                    if isTorn {
                        let rect = layout.pieceRect(torn: true)
                        piece
                            .frame(width: pieceSize, height: pieceSize)
                            .glassSurface(Circle(), interactive: true)
                            .glassIdentity("piece", in: namespace)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
        }
    }

    // MARK: Custom

    /// GlassKit's melting: the field is real capsule glass, as Apple's, so it
    /// keeps its lit rim; one metaball mask draws only the piece and the neck
    /// outside it.
    private var customBody: some View {
        let layout = layout
        let piece = layout.pieceRect(torn: isTorn)
        let swell = layout.swell
        return
            sizedField
            .padding(swell)
            .glassSurface(Capsule(), interactive: true)
            .padding(-swell)
            .background(alignment: .topLeading) {
                let canvas = layout.canvas
                // Clear content: the glass alone, as dark as Apple's at rest.
                Color.clear
                    .glassSurface(Rectangle())
                    .mask {
                        // The field's capsule is cut out: its own glass draws
                        // it. A tucked piece lies inside it, so at rest the
                        // mask leaves nothing.
                        ZStack(alignment: .topLeading) {
                            GlassBlobMask(rects: BlobRects(layout.meltRects(torn: isTorn)))
                            let field = layout.fieldMaskRect
                            Capsule()
                                .frame(width: field.width, height: field.height)
                                .offset(x: field.minX, y: field.minY)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .frame(width: canvas.width, height: canvas.height)
                    .offset(x: canvas.minX, y: canvas.minY)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                self.piece
                    .frame(width: pieceSize, height: pieceSize)
                    .contentShape(Circle())
                    .scaleEffect(piece.width / max(pieceSize, 1))
                    .opacity(isTorn ? 1 : 0)
                    .offset(
                        x: piece.midX - pieceSize / 2, y: piece.midY - pieceSize / 2
                    )
                    .allowsHitTesting(isTorn)
                    .accessibilityHidden(!isTorn)
            }
    }
}

/// Where the field's glass and the piece sit, in the field's own coordinates
/// (y grows downward; the torn piece is above the field, at negative y).
struct GlassTearOffLayout: Equatable {
    let field: CGSize
    let piece: CGFloat
    var isSwollen = false

    /// Room around the shapes for the mask's blur.
    static let margin: CGFloat = 16

    /// How far each edge of the field's glass moves out while swollen.
    var swell: EdgeInsets {
        isSwollen
            ? EdgeInsets(
                top: GlassTuning.wideSwell * 0.5, leading: GlassTuning.wideSwell,
                bottom: GlassTuning.wideSwell * 0.5, trailing: GlassTuning.wideSwell)
            : EdgeInsets()
    }

    /// The field's glass.
    var fieldRect: CGRect {
        let swell = swell
        return CGRect(
            x: -swell.leading, y: -swell.top, width: field.width + swell.leading + swell.trailing,
            height: field.height + swell.top + swell.bottom)
    }

    /// The piece's center line: over the middle of the field's rounded end.
    var pieceCenterX: CGFloat { field.width - field.height / 2 }

    /// Torn: a whole piece floating `tearGap` above the field. Tucked: a
    /// smaller piece inside the field's end, so the field's glass covers it.
    func pieceRect(torn: Bool) -> CGRect {
        if torn {
            return CGRect(
                x: pieceCenterX - piece / 2, y: -GlassTuning.tearGap - piece, width: piece, height: piece)
        }
        let size = piece * GlassTuning.tuckedShare
        return CGRect(x: pieceCenterX - size / 2, y: field.height / 2 - size / 2, width: size, height: size)
    }

    /// The area the mask draws in: the field, the torn piece's place and the margin.
    var canvas: CGRect {
        let top = GlassTuning.tearGap + piece + Self.margin
        return CGRect(
            x: -Self.margin, y: -top, width: field.width + Self.margin * 2,
            height: field.height + top + Self.margin)
    }

    /// The field's glass in the canvas's coordinates, drawn as a sharp capsule.
    var fieldMaskRect: CGRect {
        fieldRect.offsetBy(dx: -canvas.minX, dy: -canvas.minY)
    }

    /// The shapes the mask melts, in the canvas's coordinates.
    func meltRects(torn: Bool) -> [CGRect] {
        let origin = canvas.origin
        return [fieldRect, pieceRect(torn: torn)].map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
    }
}
