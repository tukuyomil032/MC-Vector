//===--- HelloWriting.swift - GlassIntroKit ---------------------------------===//
//
// This source file is part of the GlassIntroKit open source project
//
// Copyright (c) 2026 Jiaxu Li
// Licensed under the Apache License, Version 2.0
//
// See LICENSE for license information
//
// Modified by MC-Vector: this file is new. It lets an app draw the handwritten
// "hello" by itself, at any moment, over GreetingMotion's own lettering.
//
//===----------------------------------------------------------------------===//

import SwiftUI

/// The handwritten "hello" in glass, from one share of the writing to another. Moving
/// `through` from 0 to 1 writes it; moving `from` after it gathers it into the pen's end.
public struct HelloWriting: View {
    private let from: Double
    private let through: Double
    private let center: CGPoint
    private let width: CGFloat

    /// The word rests around `center`, `width` across, in the view's own coordinates.
    public init(from: Double = 0, through: Double, center: CGPoint, width: CGFloat) {
        self.from = from
        self.through = through
        self.center = center
        self.width = width
    }

    public var body: some View {
        if through > from {
            let outline = Self.outline(from: from, through: through, center: center, width: width)
            if #available(macOS 26, *) {
                Color.clear.glassEffect(.clear, in: PlacedPath(path: outline))
            } else {
                Color.clear.background(.ultraThinMaterial, in: PlacedPath(path: outline))
            }
        }
    }

    /// Where the pen is and how thick it writes, at one share of the writing.
    public nonisolated static func pen(
        at progress: Double, center: CGPoint, width: CGFloat
    ) -> (point: CGPoint, diameter: CGFloat) {
        let layout = layout(center: center, width: width)
        return (layout.penPoint(at: progress), layout.lineWidth(at: progress))
    }

    /// The written stretch as a filled outline, for a light behind the glass.
    public nonisolated static func outline(from: Double, through: Double, center: CGPoint, width: CGFloat) -> Path {
        let layout = layout(center: center, width: width)
        return layout.centerline(from: from, through: through)
            .strokedPath(
                StrokeStyle(lineWidth: layout.lineWidth(at: through), lineCap: .round, lineJoin: .round)
            )
            .normalized(eoFill: false)
    }

    private nonisolated static func layout(center: CGPoint, width: CGFloat) -> HelloLayout {
        let height = width * HelloLettering.designSize.height / HelloLettering.designSize.width
        return HelloLayout(
            restingFrame: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height))
    }
}
