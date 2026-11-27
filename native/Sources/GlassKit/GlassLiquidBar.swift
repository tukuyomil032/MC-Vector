// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Who melts neighboring glass together and tears it apart.
public enum GlassMeltStyle: String, Sendable, CaseIterable {
    /// GlassEffectContainer and glassEffectID (macOS 26; nothing melts on 15).
    case system
    /// GlassKit's own metaball mask: the neck, the tear and the overshoot are
    /// ours to tune, and it works on macOS 15 too.
    case custom
}

/// A press played from code instead of the pointer (debug demos and captures):
/// the button `id` is held and dragged by `drag`.
public struct GlassScriptedPress: Equatable, Sendable {
    public var id: String
    public var drag: CGSize

    public init(id: String, drag: CGSize = .zero) {
        self.id = id
        self.drag = drag
    }
}

/// Where a dragged button lands relative to the button it is dropped on.
public enum GlassDropPlacement: Sendable {
    /// The left quarter: before it.
    case before
    /// The middle: onto it, joining its group.
    case onto
    /// The right quarter: after it.
    case after
}

/// Turns a liquid bar into its own customization mode (like a toolbar while
/// Customize Toolbar is open): buttons are dragged instead of pressed, and
/// ⌘-click selects them.
public struct GlassBarEditing: Sendable {
    public var selected: Set<String>
    public var toggleSelection: @MainActor @Sendable (String) -> Void
    /// (dragged id, the id it was dropped on, where).
    public var drop: @MainActor @Sendable (String, String, GlassDropPlacement) -> Void

    public init(
        selected: Set<String>, toggleSelection: @escaping @MainActor @Sendable (String) -> Void,
        drop: @escaping @MainActor @Sendable (String, String, GlassDropPlacement) -> Void
    ) {
        self.selected = selected
        self.toggleSelection = toggleSelection
        self.drop = drop
    }
}

extension EnvironmentValues {
    @Entry public var glassMeltStyle: GlassMeltStyle = .custom
    @Entry public var glassScriptedPress: GlassScriptedPress?
    @Entry public var glassBarEditing: GlassBarEditing?
}

/// One button of a liquid bar.
public struct GlassBarSlot: Identifiable {
    public let id: String
    public var width: CGFloat
    public var help: String
    public var isEnabled: Bool
    public var action: () -> Void
    public var label: AnyView

    public init(
        id: String, width: CGFloat = 36, help: String, isEnabled: Bool = true,
        action: @escaping () -> Void = {}, @ViewBuilder label: () -> some View
    ) {
        self.id = id
        self.width = width
        self.help = help
        self.isEnabled = isEnabled
        self.action = action
        self.label = AnyView(label())
    }
}

/// A row of glass groups that behaves like iOS 26 glass: buttons in a group
/// share one piece of glass, groups melt together and tear apart when the
/// grouping changes, a held button swells and reaches toward the pointer, and
/// when the set of buttons changes the glass flows into its new shape while
/// the contents blur through the change.
public struct GlassLiquidBar: View {
    private let groups: [[GlassBarSlot]]
    private let universe: [String]
    private let height: CGFloat

    @Environment(\.glassMeltStyle) private var meltStyle
    @Environment(\.glassPressStyle) private var pressStyle
    @Environment(\.glassAppearance) private var appearance
    @Namespace private var namespace

    /// `universe` lists every id the bar can ever show, in order, so a button
    /// that leaves melts into its neighbor instead of vanishing.
    public init(groups: [[GlassBarSlot]], universe: [String], height: CGFloat = 34) {
        self.groups = groups
        self.universe = universe
        self.height = height
    }

    private var layoutKey: [[String]] { groups.map { $0.map(\.id) } }

    public var body: some View {
        GlassMotionReader { motion in
            Group {
                if meltStyle == .system, appearance.usesLiquidGlass {
                    systemBar
                } else {
                    GlassLiquidCanvas(groups: groups, universe: universe, height: height, pressStyle: pressStyle)
                }
            }
            .animation(motion.liquid, value: layoutKey)
            .keyframeAnimator(initialValue: CGFloat(0), trigger: Set(groups.joined().map(\.id))) { content, blur in
                content.blur(radius: blur)
            } keyframes: { _ in
                CubicKeyframe(GlassTuning.morphBlur, duration: 0.09 * appearance.slowdown)
                CubicKeyframe(0, duration: 0.16 * appearance.slowdown)
            }
        }
    }

    /// Apple's melting: one glass piece per button in a GlassEffectContainer.
    private var systemBar: some View {
        GlassGroup(spacing: 4) {
            HStack(spacing: GlassTuning.groupGap) {
                // One piece of glass per group (as iOS draws a group), held and
                // stretched as a whole; it keeps its identity by its first button.
                ForEach(groups, id: \.first?.id) { group in
                    HStack(spacing: 0) {
                        ForEach(group) { slot in
                            Button(action: slot.action) {
                                slot.label.frame(width: slot.width, height: height).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(!slot.isEnabled)
                            .opacity(slot.isEnabled ? 1 : 0.4)
                            .help(slot.help)
                            .modifier(GlassBarEditable(id: slot.id, width: slot.width, height: height))
                        }
                    }
                    .padding(.horizontal, group.count > 1 ? 4 : 0)
                    .glassPressSurface(
                        Capsule(), ids: Set(group.map(\.id)), identity: group.first?.id ?? "", in: namespace)
                }
            }
        }
    }
}

/// GlassKit's own liquid bar: lays the buttons out itself, so the glass can be
/// one metaball mask over all of them.
private struct GlassLiquidCanvas: View {
    let groups: [[GlassBarSlot]]
    let universe: [String]
    let height: CGFloat
    let pressStyle: GlassPressStyle

    private struct Press: Equatable {
        var id: String
        var location: CGPoint
        var drag: CGSize
    }

    @State private var pointerPress: Press?
    @Environment(\.glassScriptedPress) private var scripted

    /// The pointer's press, or a scripted one placed on its button's center.
    private var press: Press? {
        if let pointerPress { return pointerPress }
        guard let scripted, pressStyle != .system, let center = restingCenter(scripted.id) else { return nil }
        return Press(
            id: scripted.id,
            location: CGPoint(x: center.x + scripted.drag.width, y: center.y + scripted.drag.height),
            drag: scripted.drag)
    }
    /// Room around the buttons for swelling and for the blur of the mask.
    private let margin: CGFloat = 16

    var body: some View {
        GlassMotionReader { motion in
            let placed = placements
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .glassSurface(Rectangle())
                    .mask { GlassBlobMask(rects: BlobRects(meltRects(placed))) }
                GlassBlobMask(rects: BlobRects(meltRects(placed)), rimOnly: true)
                    .opacity(0.14)
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                ForEach(Array(groups.joined())) { slot in
                    if let rect = placed[slot.id] {
                        button(slot, rect: rect)
                    }
                }
            }
            .frame(width: totalWidth + margin * 2, height: height + margin * 2)
            .padding(-margin)
            .coordinateSpace(.named(Self.space))
            .animation(press == nil ? motion.release : motion.press, value: press?.id)
            .animation(
                press == nil ? motion.release : .interactiveSpring(response: 0.18, dampingFraction: 0.8),
                value: press?.drag)
        }
    }

    private static let space = "glassLiquidBar"

    private func button(_ slot: GlassBarSlot, rect: CGRect) -> some View {
        let pressed = press?.id == slot.id
        let held = pressed ? heldShape(slot.width) : .rest
        return slot.label
            .frame(width: slot.width, height: height)
            .modifier(GlassContentShader(isApplied: pressStyle == .shader, isOn: pressed, stretch: stretch))
            .scaleEffect(held.contentScale)
            .overlay {
                if pressed { glow(in: rect) }
            }
            .opacity(slot.isEnabled ? 1 : 0.4)
            .position(x: rect.midX, y: rect.midY)
            .help(slot.help)
            .transition(.opacity.combined(with: .scale(scale: 0.6)))
            .modifier(GlassBarEditable(id: slot.id, width: slot.width, height: height))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        guard slot.isEnabled, pressStyle != .system else { return }
                        pointerPress = Press(id: slot.id, location: value.location, drag: value.translation)
                    }
                    .onEnded { value in
                        let wasDrag = hypot(value.translation.width, value.translation.height) > 24
                        pointerPress = nil
                        if slot.isEnabled, !wasDrag { slot.action() }
                    },
                isEnabled: !isEditing
            )
    }

    @Environment(\.glassBarEditing) private var editing
    private var isEditing: Bool { editing != nil }

    private func glow(in rect: CGRect) -> some View {
        Capsule()
            .fill(
                RadialGradient(
                    colors: [.white.opacity(GlassTuning.pointerGlow), .white.opacity(GlassTuning.pressGlow * 0.5)],
                    center: UnitPoint(
                        x: ((press?.location.x ?? rect.midX) - rect.minX) / max(rect.width, 1),
                        y: ((press?.location.y ?? rect.midY) - rect.minY) / max(rect.height, 1)),
                    startRadius: 0, endRadius: height * 1.3)
            )
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    // MARK: Layout

    private var totalWidth: CGFloat {
        let widths = groups.map { $0.reduce(0) { $0 + $1.width } }
        return widths.reduce(0, +) + GlassTuning.groupGap * CGFloat(max(groups.count - 1, 0))
    }

    /// Each visible button's resting place, then swollen and stretched if held.
    private var placements: [String: CGRect] {
        var result: [String: CGRect] = [:]
        var left = margin
        for group in groups {
            for slot in group {
                var rect = CGRect(x: left, y: margin, width: slot.width, height: height)
                if press?.id == slot.id { rect = pressed(rect, width: slot.width) }
                result[slot.id] = rect
                left += slot.width
            }
            left += GlassTuning.groupGap
        }
        return result
    }

    /// Where a button sits when nothing is held.
    private func restingCenter(_ id: String) -> CGPoint? {
        var left = margin
        for group in groups {
            for slot in group {
                if slot.id == id { return CGPoint(x: left + slot.width / 2, y: margin + height / 2) }
                left += slot.width
            }
            left += GlassTuning.groupGap
        }
        return nil
    }

    /// The stretch toward the drag, in points.
    private var stretch: CGSize {
        guard let drag = press?.drag, pressStyle != .system else { return .zero }
        return GlassStretchShape.stretch(drag, height: height)
    }

    private func heldShape(_ width: CGFloat) -> GlassStretchShape {
        .held(size: CGSize(width: width, height: height), drag: press?.drag ?? .zero)
    }

    /// Swells, stretches toward the drag and follows it a little (GlassStretchShape).
    private func pressed(_ rect: CGRect, width: CGFloat) -> CGRect {
        heldShape(width).applied(to: rect)
    }

    /// The shapes the mask melts: buttons in one group overlap so they read as
    /// one capsule; a button not shown collapses into its left neighbor.
    private func meltRects(_ placed: [String: CGRect]) -> [CGRect] {
        let overlap = height * 0.45
        var groupOf: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for slot in group { groupOf[slot.id] = index }
        }
        var last = CGPoint(x: margin, y: margin + height / 2)
        return universe.map { id in
            guard let rect = placed[id], let group = groupOf[id] else {
                return CGRect(x: last.x, y: last.y, width: 0, height: 0)
            }
            let ids = groups[group].map(\.id)
            let index = ids.firstIndex(of: id) ?? 0
            let left = index > 0 ? overlap : 0
            let right = index < ids.count - 1 ? overlap : 0
            last = CGPoint(x: rect.maxX, y: rect.midY)
            return CGRect(x: rect.minX - left, y: rect.minY, width: rect.width + left + right, height: rect.height)
        }
    }
}

/// While the bar is being customized: drag a button to move it, drop one on
/// another (its left or right quarter places it beside, the middle joins its
/// group), ⌘-click to select. Selected buttons get a ring.
private struct GlassBarEditable: ViewModifier {
    let id: String
    let width: CGFloat
    let height: CGFloat
    @Environment(\.glassBarEditing) private var editing

    func body(content: Content) -> some View {
        if let editing {
            content
                .overlay {
                    if editing.selected.contains(id) {
                        Capsule().strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
                .contentShape(Capsule())
                .onTapGesture {
                    if NSEvent.modifierFlags.contains(.command) { editing.toggleSelection(id) }
                }
                .draggable(id)
                .dropDestination(for: String.self) { ids, location in
                    guard let dragged = ids.first, dragged != id else { return false }
                    let share = location.x / max(width, 1)
                    editing.drop(dragged, id, share < 0.25 ? .before : share > 0.75 ? .after : .onto)
                    return true
                }
        } else {
            content
        }
    }
}
