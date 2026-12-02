// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// How a held piece of glass answers the pointer.
public enum GlassPressStyle: String, Sendable, CaseIterable {
    /// Only what the system's interactive glass does (very little on macOS).
    case system
    /// GlassKit's own: swell, a glow under the pointer, stretch toward a drag,
    /// and a dip below rest size on release.
    case spring
    /// `spring`, plus a Metal shader that bends the contents toward the drag
    /// and splits their colors at the rim, and a rim light on the pulled side.
    case shader
}

extension EnvironmentValues {
    @Entry public var glassPressStyle: GlassPressStyle = .spring
}

/// A piece of glass that answers being held the way iOS 26 glass does under a
/// finger. The glass is drawn behind the contents and grows by
/// GlassStretchShape, so the contents keep their layout and stay on the
/// glass's center, and a held piece never covers its neighbors.
struct GlassPressSurface<S: Shape>: ViewModifier {
    let shape: S
    var interactive = true
    var tint: Color?
    /// False for text fields: they swell, but a drag there selects text.
    var stretches = true
    /// The buttons on this piece, so a scripted press (demos, captures, a
    /// picker's thumb) can hold it.
    var ids: Set<String> = []
    /// False when the press comes only from a GlassScriptedPress.
    var tracksPointer = true
    /// The most each edge may move out while held.
    var limits = GlassStretchLimits.sideways
    /// Ties the glass to an identity in a GlassGroup (melting, morphing).
    var identity: (id: String, namespace: Namespace.ID)?
    /// Swells gently whatever its size (a toolbar's pieces).
    var compact = false

    @Environment(\.glassPressStyle) private var style
    @Environment(\.glassScriptedPress) private var scripted
    @State private var pointerPressed = false
    @State private var pointerLocation = CGPoint.zero
    @State private var pointerDrag = CGSize.zero
    @State private var size = CGSize.zero

    private var scriptedHere: GlassScriptedPress? {
        guard let scripted, ids.contains(scripted.id) else { return nil }
        return scripted
    }

    private var isPressed: Bool { pointerPressed || scriptedHere != nil }

    private var drag: CGSize {
        guard stretches else { return .zero }
        return pointerPressed ? pointerDrag : scriptedHere?.drag ?? .zero
    }

    private var location: CGPoint {
        if pointerPressed { return pointerLocation }
        return CGPoint(x: size.width / 2 + drag.width, y: size.height / 2 + drag.height)
    }

    private var held: GlassStretchShape {
        isPressed ? .held(size: size, drag: drag, stretches: stretches, limits: limits, compact: compact) : .rest
    }

    func body(content: Content) -> some View {
        if style == .system {
            content.glassSurface(shape, interactive: interactive, tint: tint).modifier(identityModifier)
        } else {
            GlassMotionReader { motion in
                let held = held
                // Scoped to the press's own modifiers: an `.animation(_:value:)`
                // here would also take over whatever else moves this piece in
                // the same update (a picker's thumb sliding to a new segment
                // then overshot its strip by tens of points on release).
                let animation = pressAnimation(motion)
                let moved =
                    content
                    .animation(animation) {
                        $0.scaleEffect(held.contentScale).offset(held.contentShift)
                    }
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: {
                        size = $0
                    }
                // Padding grows the glass past the resting frame; the negative
                // padding after it gives the layout its resting size back.
                glass(
                    moved.animation(animation) {
                        $0.padding(
                            EdgeInsets(
                                top: held.top, leading: held.leading, bottom: held.bottom, trailing: held.trailing))
                    },
                    frame: held.applied(to: CGRect(origin: .zero, size: size)),
                    animation: animation
                )
                .animation(animation) {
                    $0.padding(
                        EdgeInsets(
                            top: -held.top, leading: -held.leading, bottom: -held.bottom, trailing: -held.trailing))
                }
                // On the whole piece, glass included: a layer effect on the
                // contents alone would cut them off from the glass, and labels
                // drawn with the glass's vibrancy would vanish. Never on text
                // fields (a layer effect cannot draw their AppKit text view).
                .modifier(
                    GlassContentShader(
                        isApplied: style == .shader && stretches, isOn: isPressed,
                        stretch: GlassStretchShape.stretch(drag, height: size.height))
                )
                .simultaneousGesture(pointer, isEnabled: tracksPointer)
                // A pull-down menu opens on mouse-down and keeps the mouse-up
                // for itself, so the press gesture never ends; end the press
                // when the menu closes (seen in a real-click trace: pressed
                // stayed true after the Group and New menus closed).
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
                    guard pointerPressed else { return }
                    pointerPressed = false
                    pointerDrag = .zero
                }
                .onChange(of: held) { _, new in
                    GlassDebug.log(
                        traceTag("held"),
                        String(
                            format: "pressed=%@ pointer=%@ scripted=%@ drag=(%.1f,%.1f) "
                                + "out t=%.1f l=%.1f b=%.1f r=%.1f limits l=%.1f r=%.1f",
                            "\(isPressed)", "\(pointerPressed)", "\(scriptedHere != nil)", drag.width, drag.height,
                            new.top, new.leading, new.bottom, new.trailing, limits.leading, limits.trailing))
                }
            }
        }
    }

    /// Quick and firm while held (following the drag), loose on release so the
    /// glass dips below rest size once before settling.
    private func pressAnimation(_ motion: GlassMotion) -> Animation? {
        guard isPressed else { return motion.release }
        return drag == .zero ? motion.press : .interactiveSpring(response: 0.18, dampingFraction: 0.8)
    }

    /// Debug-trace tag naming this piece by its ids.
    private func traceTag(_ event: String) -> String {
        "glass[\(ids.sorted().joined(separator: ","))] \(event)"
    }

    private var identityModifier: GlassIdentityIfAny {
        GlassIdentityIfAny(identity: identity)
    }

    private var pointer: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                pointerPressed = true
                pointerLocation = value.location
                pointerDrag = value.translation
            }
            .onEnded { _ in
                pointerPressed = false
                pointerDrag = .zero
            }
    }

    /// Puts the (padded) contents on the glass, with the glow and rim over it.
    /// The contents stay the glass's own contents, so the glass is drawn
    /// behind them (in a GlassEffectContainer too). Not interactive glass:
    /// that would add Apple's own swell under a real pointer on top of
    /// GlassKit's, and it ignores the limits (a thumb would leave its strip).
    private func glass(_ padded: some View, frame: CGRect, animation: Animation?) -> some View {
        padded
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                GlassDebug.log(traceTag("glass.laidOut"), GlassDebug.rect($0))
            }
            .glassSurface(shape, interactive: interactive, tint: tint)
            .modifier(identityModifier)
            .overlay {
                ZStack {
                    glow(in: frame)
                    if style == .shader { rim }
                }
                .animation(animation) { $0.opacity(isPressed ? 1 : 0) }
                .allowsHitTesting(false)
            }
    }

    /// The glass brightens while held, most under the pointer (shown and
    /// hidden by the overlay's opacity).
    private func glow(in frame: CGRect) -> some View {
        ZStack {
            shape.fill(.white.opacity(GlassTuning.pressGlow))
            shape.fill(
                RadialGradient(
                    colors: [.white.opacity(GlassTuning.pointerGlow), .clear],
                    center: UnitPoint(
                        x: frame.width > 0 ? (location.x - frame.minX) / frame.width : 0.5,
                        y: frame.height > 0 ? (location.y - frame.minY) / frame.height : 0.5),
                    startRadius: 0, endRadius: max(size.height * 1.4, 30)))
        }
        .blendMode(.plusLighter)
    }

    /// A thin light along the rim, brightest on the side being pulled.
    private var rim: some View {
        let length = max(hypot(drag.width, drag.height), 1)
        let toward = CGSize(width: drag.width / length, height: drag.height / length)
        let strength = GlassTuning.rimLight
        return
            shape
            .stroke(
                LinearGradient(
                    colors: [.white.opacity(strength), .white.opacity(strength * 0.2)],
                    startPoint: UnitPoint(x: 0.5 + toward.width * 0.5, y: 0.5 + toward.height * 0.5),
                    endPoint: UnitPoint(x: 0.5 - toward.width * 0.5, y: 0.5 - toward.height * 0.5)),
                lineWidth: 1.2
            )
            .blendMode(.plusLighter)
    }
}

/// GlassIdentity when there is one.
private struct GlassIdentityIfAny: ViewModifier {
    let identity: (id: String, namespace: Namespace.ID)?

    func body(content: Content) -> some View {
        if let identity {
            content.glassIdentity(identity.id, in: identity.namespace)
        } else {
            content
        }
    }
}

extension View {
    /// Puts the view on glass that swells, glows and stretches while held
    /// (GlassKit's motion; see GlassPressStyle). Use it instead of
    /// `glassSurface` for anything the pointer presses.
    /// - Parameters:
    ///   - stretches: false for text fields (they only swell).
    ///   - ids: the buttons on this piece, so a GlassScriptedPress can hold it.
    ///   - tracksPointer: false when only a GlassScriptedPress holds it.
    ///   - limits: the most each edge may move out (for a piece inside a frame).
    public func glassPressSurface<S: Shape>(
        _ shape: S, interactive: Bool = true, tint: Color? = nil, stretches: Bool = true,
        ids: Set<String> = [], tracksPointer: Bool = true, limits: GlassStretchLimits = .sideways
    ) -> some View {
        modifier(
            GlassPressSurface(
                shape: shape, interactive: interactive, tint: tint, stretches: stretches, ids: ids,
                tracksPointer: tracksPointer, limits: limits))
    }

    /// The same, tied to `id` in a GlassGroup so it melts and morphs.
    /// - Parameters:
    ///   - tracksPointer: false while a bar is customized (its buttons are
    ///     dragged, and AppKit keeps a drag's mouse-up, so a press would stay held).
    ///   - compact: swells gently whatever its size (a toolbar's pieces).
    func glassPressSurface<S: Shape>(
        _ shape: S, ids: Set<String>, identity id: String, in namespace: Namespace.ID,
        tracksPointer: Bool = true, compact: Bool = false
    ) -> some View {
        modifier(
            GlassPressSurface(
                shape: shape, ids: ids, tracksPointer: tracksPointer, identity: (id, namespace), compact: compact))
    }
}
