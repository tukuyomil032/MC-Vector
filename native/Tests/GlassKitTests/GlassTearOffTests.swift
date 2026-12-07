// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SwiftUI
import Testing

@testable import GlassKit

struct GlassTearOffTests {
    private let layout = GlassTearOffLayout(field: CGSize(width: 300, height: 40), piece: 36)

    @Test func tornPieceFloatsAboveTheFieldsRoundedEnd() {
        let rect = layout.pieceRect(torn: true)
        #expect(rect.midX == 280)
        #expect(rect.maxY == -GlassTuning.tearGap)
        #expect(rect.size == CGSize(width: 36, height: 36))
    }

    @Test func tuckedPieceSitsInsideTheField() {
        let rect = layout.pieceRect(torn: false)
        #expect(CGRect(origin: .zero, size: layout.field).contains(rect))
        #expect(rect.width == 36 * GlassTuning.tuckedShare)
        #expect(rect.midX == layout.pieceRect(torn: true).midX)
    }

    @Test func tuckedPieceStaysInsideTheCapsulesRoundedEnd() {
        // The custom mask cuts the field's capsule out, so a tucked piece
        // wholly inside it draws nothing over the field's own glass at rest.
        let rect = layout.pieceRect(torn: false)
        let center = CGPoint(x: layout.field.width - layout.field.height / 2, y: layout.field.height / 2)
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY),
        ]
        #expect(corners.allSatisfy { hypot($0.x - center.x, $0.y - center.y) <= layout.field.height / 2 })
    }

    @Test func tornPieceIsFartherThanTheMeltRadius() {
        // A gap wider than the blur leaves no neck once torn.
        #expect(GlassTuning.tearGap > GlassTuning.meltRadius)
    }

    @Test func canvasHoldsBothShapesWithMargin() {
        let canvas = layout.canvas
        #expect(
            canvas.insetBy(dx: GlassTearOffLayout.margin - 1, dy: GlassTearOffLayout.margin - 1)
                .contains(layout.pieceRect(torn: true)))
        #expect(canvas.contains(layout.fieldRect))
        let rects = layout.meltRects(torn: true)
        #expect(rects.count == 2)
        #expect(rects.allSatisfy { $0.minX >= 0 && $0.minY >= 0 })
    }

    @Test func swollenFieldGrowsWithoutMovingItsCenter() {
        var swollen = layout
        swollen.isSwollen = true
        let rect = swollen.fieldRect
        #expect(rect.width == 300 + GlassTuning.wideSwell * 2)
        #expect(rect.height == 40 + GlassTuning.wideSwell)
        #expect(rect.midX == 150)
        #expect(rect.midY == 20)
        #expect(layout.fieldRect == CGRect(x: 0, y: 0, width: 300, height: 40))
    }

    @Test func fieldMaskIsTheFieldsGlassInTheCanvas() {
        // The sharp capsule sits exactly where the melted field does.
        #expect(layout.fieldMaskRect == layout.meltRects(torn: false)[0])
        var swollen = layout
        swollen.isSwollen = true
        #expect(swollen.fieldMaskRect == swollen.meltRects(torn: true)[0])
        #expect(swollen.fieldMaskRect.size == swollen.fieldRect.size)
    }
}
