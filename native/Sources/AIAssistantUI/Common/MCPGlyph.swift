import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; removed Hydra and catalog dependencies and localized accessibility text. Not the original Droppy Code.
import AppKit
import SwiftUI

@available(macOS 26, *)
struct MCPGlyph: View {
    let server: String
    var size: CGFloat = 20
    var isRunning = false
    var status: ToolCall.Status?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if isRunning {
                MCPBreathRing(color: NSColor(accent.opacity(0.55)).cgColor, lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            }
            Image(systemName: "server.rack")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(accent)
                .padding(size * 0.22)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let badge = badgeSymbol {
                badgeView(symbol: badge.symbol, color: badge.color)
            }
        }
        .accessibilityLabel(
            Text(verbatim: t("native.assistant.common.mcpTool", "{server} MCP tool", ["server": server])))
    }

    private var accent: Color {
        let hash = server.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
        let palette: [Color] = [.blue, .purple, .teal, .orange, .indigo]
        return palette[Int(hash % UInt64(palette.count))]
    }

    private var badgeSymbol: (symbol: String, color: Color)? {
        switch status {
        case .failed: ("xmark", Chrome.danger)
        case .declined: ("hand.raised.slash", Chrome.warning)
        default: nil
        }
    }

    private func badgeView(symbol: String, color: Color) -> some View {
        let diameter = max(8, size * 0.5)
        return ZStack {
            Circle().fill(color)
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.55, weight: .heavy))
                .foregroundStyle(.white)
        }
        .frame(width: diameter, height: diameter)
        .overlay {
            Circle().strokeBorder(
                colorScheme == .dark ? Color.black.opacity(0.55) : Color.white.opacity(0.95),
                lineWidth: max(1, diameter * 0.12))
        }
        .offset(x: diameter * 0.3, y: diameter * 0.3)
        .transition(.scale.combined(with: .opacity))
    }
}

/// The breathing ring around a running MCP tool, drawn on the render server so animation
/// frames do not rebuild the surrounding timeline row.
@available(macOS 26, *)
struct MCPBreathRing: NSViewRepresentable {
    let color: CGColor
    let lineWidth: CGFloat

    func makeNSView(context: Context) -> MCPBreathRingView {
        let view = MCPBreathRingView()
        view.configure(color: color, lineWidth: lineWidth)
        return view
    }

    func updateNSView(_ view: MCPBreathRingView, context: Context) {
        view.configure(color: color, lineWidth: lineWidth)
    }
}

@available(macOS 26, *)
final class MCPBreathRingView: NSView {
    private let ring = CAShapeLayer()
    private var lineWidth: CGFloat = 0

    private static let animationKey = "breath"
    private static let period: CFTimeInterval = 1.6
    private static let restingScale: CGFloat = 1.05
    private static let swollenScale: CGFloat = 1.5
    private static let restingOpacity: Float = 0.9

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        ring.fillColor = nil
        ring.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        ring.actions = [
            "path": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull(), "bounds": NSNull(),
            "position": NSNull(), "opacity": NSNull(), "transform": NSNull(), "contentsScale": NSNull(),
        ]
        layer?.addSublayer(ring)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidBecomeActive), name: NSApplication.didBecomeActiveNotification,
            object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(color: CGColor, lineWidth: CGFloat) {
        let resized = lineWidth != self.lineWidth
        self.lineWidth = lineWidth
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeColor = color
        ring.lineWidth = lineWidth
        CATransaction.commit()
        if resized { placeRing() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        matchBackingScale()
        installAnimation()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchBackingScale()
    }

    @objc private func applicationDidBecomeActive() {
        guard window != nil else { return }
        installAnimation()
    }

    override func layout() {
        super.layout()
        placeRing()
    }

    private func matchBackingScale() {
        guard let scale = window?.backingScaleFactor else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.contentsScale = scale
        CATransaction.commit()
    }

    private func placeRing() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.bounds = bounds
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.path = CGPath(ellipseIn: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), transform: nil)
        CATransaction.commit()
    }

    private func installAnimation() {
        ring.removeAnimation(forKey: Self.animationKey)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.opacity = Self.restingOpacity
        ring.transform = CATransform3DMakeScale(Self.restingScale, Self.restingScale, 1)
        CATransaction.commit()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let swell = CABasicAnimation(keyPath: "transform.scale")
        swell.fromValue = Self.restingScale
        swell.toValue = Self.swollenScale
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Self.restingOpacity
        fade.toValue = 0
        for animation in [swell, fade] {
            animation.duration = Self.period
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        }
        let breath = CAAnimationGroup()
        breath.animations = [swell, fade]
        breath.duration = Self.period
        breath.repeatCount = .infinity
        breath.beginTime = ring.convertTime(1, from: nil)
        breath.isRemovedOnCompletion = false
        ring.add(breath, forKey: Self.animationKey)
    }
}
