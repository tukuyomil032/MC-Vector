// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import SwiftUI

/// Darkens the app's windows except for a hole around a control, toolbar and title bar included,
/// and puts the setup guide's card beside it.
///
/// It is a child window over the lit one and larger than it, so that the card also fits beside a
/// sheet. macOS sends a click on a fully clear pixel to the window below, so the hole works as the
/// real control while the dark part takes every other click.
@MainActor
final class SpotlightWindow {
    /// What it shows, in screen coordinates (from the bottom left).
    struct Scene: Equatable {
        /// The windows that go dark, the lit one first.
        var windows: [CGRect]
        /// The lit control. Without one nothing is dark.
        var hole: CGRect?
        var card: GuideCardContent?
        /// The part of the screen the card may use.
        var screen: CGRect?
    }

    /// The room for a card beside the windows.
    nonisolated private static let margin: CGFloat = 330

    private var overlay: NSWindow?
    private weak var parent: NSWindow?
    private var scene: Scene?
    private let model = SpotlightModel()

    var window: NSWindow? { overlay }

    /// Shows `scene` over `parent`, or moves there from what it showed before.
    func show(_ scene: Scene, over parent: NSWindow, perform: @escaping (GuideCardContent.Action) -> Void = { _ in }) {
        model.perform = perform
        guard scene != self.scene || parent !== self.parent else { return }
        let old = self.scene
        let overlay = overlay(over: parent)
        self.scene = scene
        let canvas = Self.canvas(for: scene)
        let isMoved = overlay.frame != canvas
        if isMoved { overlay.setFrame(canvas, display: true) }
        let update = { [model] in
            model.size = canvas.size
            model.windows = scene.windows.map { Self.flip($0, in: canvas) }
            model.hole = scene.hole.map { Self.hole(around: $0, in: canvas) }
            model.card = scene.card
        }
        // The dark follows a moved or resized window at once; only a new step is animated.
        let isNewStep = scene.card?.step != old?.card?.step || (scene.hole == nil) != (old?.hole == nil)
        if isNewStep, !isMoved { withAnimation(Motion.spring, update) } else { update() }
    }

    func dismiss() {
        if let overlay {
            parent?.removeChildWindow(overlay)
            overlay.orderOut(nil)
        }
        overlay = nil
        parent = nil
        scene = nil
    }

    private func overlay(over parent: NSWindow) -> NSWindow {
        if let overlay, parent === self.parent { return overlay }
        dismiss()
        self.parent = parent
        let overlay = NSWindow(contentRect: parent.frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isReleasedWhenClosed = false
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.animationBehavior = .none
        overlay.contentView = SpotlightHostingView(rootView: SpotlightView(model: model))
        self.overlay = overlay
        overlay.alphaValue = 0
        parent.addChildWindow(overlay, ordered: .above)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            overlay.animator().alphaValue = 1
        }
        return overlay
    }

    /// The overlay's frame: the windows and, for a card, the room around them that is on the screen.
    nonisolated static func canvas(for scene: Scene) -> CGRect {
        let windows = scene.windows.reduce(CGRect.null) { $0.union($1) }
        guard scene.card != nil, let screen = scene.screen else { return windows }
        return windows.insetBy(dx: -margin, dy: -margin).intersection(screen).union(windows)
    }

    /// The hole in the overlay's top-left coordinates, `padding` larger than the control's
    /// screen frame (bottom-left coordinates).
    nonisolated static func hole(around control: CGRect, in window: CGRect, padding: CGFloat = 8) -> CGRect {
        flip(control, in: window).insetBy(dx: -padding, dy: -padding)
    }

    nonisolated private static func flip(_ rect: CGRect, in window: CGRect) -> CGRect {
        CGRect(x: rect.minX - window.minX, y: window.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

@MainActor
@Observable
private final class SpotlightModel {
    var size = CGSize.zero
    var windows: [CGRect] = []
    var hole: CGRect?
    var card: GuideCardContent?
    @ObservationIgnored var perform: (GuideCardContent.Action) -> Void = { _ in }
}

/// The overlay never becomes the key window, so its buttons have to take the first click.
private final class SpotlightHostingView: NSHostingView<SpotlightView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct SpotlightView: View {
    let model: SpotlightModel
    @State private var cardSize = CGSize(width: SetupGuideCard.width, height: 130)

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let hole = model.hole {
                SpotlightShade(windows: model.windows, hole: hole)
                    .fill(.black.opacity(0.45))
                    .transition(.opacity)
                SpotlightRing(hole: hole)
                    .transition(.opacity)
            }
            if let card = model.card {
                let bounds = CGRect(origin: .zero, size: model.size)
                let origin = GuideCardPlacement.origin(
                    of: cardSize, around: model.hole, in: bounds, window: model.windows.first ?? bounds)
                SetupGuideCard(content: card, perform: { model.perform($0) })
                    .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
                    .id(card.step)
                    .transition(.motionRise)
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .environment(\.locale, Locale(identifier: L10n.language))
    }
}

/// The accent ring around the lit control; it breathes until the control is pressed.
private struct SpotlightRing: View {
    let hole: CGRect
    @State private var isWide = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightShade.radius(of: hole), style: .continuous)
        shape.stroke(Color.accentColor, lineWidth: 2)
            .overlay {
                // Outside only: a pixel that is drawn in the hole would take the click there.
                shape.inset(by: -4).stroke(Color.accentColor, lineWidth: 4).opacity(isWide ? 0.45 : 0.1)
            }
            .frame(width: hole.width, height: hole.height)
            .offset(x: hole.minX, y: hole.minY)
            .allowsHitTesting(false)
            .onAppear {
                guard !Motion.isReduced else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { isWide = true }
            }
    }
}

private struct SpotlightShade: Shape {
    let windows: [CGRect]
    var hole: CGRect

    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    static func radius(of hole: CGRect) -> CGFloat { min(hole.height / 2, 18) }

    func path(in rect: CGRect) -> Path {
        let dark = windows.reduce(Path()) {
            $0.union(Path(roundedRect: $1, cornerRadius: 16, style: .continuous))
        }
        return dark.subtracting(Path(roundedRect: hole, cornerRadius: Self.radius(of: hole), style: .continuous))
    }
}

extension NSWindow {
    /// The screen frame of a toolbar item, or nil while it is hidden, removed or in the » menu.
    func toolbarItemFrame(_ id: String) -> CGRect? {
        guard let view = toolbar?.visibleItems?.first(where: { $0.itemIdentifier.rawValue == id })?.view,
            let host = view.window, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0
        else { return nil }
        return host.convertToScreen(view.convert(view.bounds, to: nil))
    }
}
