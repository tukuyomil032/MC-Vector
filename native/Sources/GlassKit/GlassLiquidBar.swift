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

extension EnvironmentValues {
    @Entry public var glassMeltStyle: GlassMeltStyle = .custom
    @Entry public var glassScriptedPress: GlassScriptedPress?
    @Entry public var glassBarEditing: GlassBarEditing?
}

/// A row of glass groups that behaves like iOS 26 glass: buttons in a group
/// share one piece of glass, groups melt together and tear apart when the
/// grouping changes, a held button swells and reaches toward the pointer, and
/// when the set of buttons changes the glass flows into its new shape while
/// the contents blur through the change.
public struct GlassLiquidBar: View {
    let groups: [[GlassBarSlot]]
    let universe: [String]
    let height: CGFloat

    @Environment(\.glassMeltStyle) private var meltStyle
    @Environment(\.glassHaptics) private var haptics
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

    /// Ids and widths: a button coming or going, or one widening (a search
    /// field opening), flows the glass into its new shape.
    var layoutKey: [[String]] { GlassLiquidBarLayout.layoutKey(for: groups) }

    public var body: some View {
        GlassMotionReader { motion in
            Group {
                if meltStyle == .system, appearance.usesLiquidGlass {
                    systemBar
                } else {
                    GlassLiquidCanvas(groups: groups, universe: universe, height: height, pressStyle: pressStyle)
                }
            }
            // A drag hovering onto a group holds it toward the pointer.
            .environment(\.glassScriptedPress, GlassBarDrag.shared.magnet ?? scripted)
            // A tap as a dragged button catches on a group (the magnet).
            .onChange(of: GlassBarDrag.shared.magnet != nil) { _, caught in
                if caught { GlassHaptics.tap("magnet", enabled: haptics) }
            }
            .animation(motion.liquid, value: layoutKey)
            // The whole bar blurs while the set of buttons changes (iOS's
            // screen switch). Not while customizing: there only the dropped
            // button clears (GlassBarLanding), and the preview of a drag
            // moves without blurring.
            .glassBlurPulse(blurs)
            .onChange(of: Set(groups.joined().map(\.id))) {
                if GlassLiquidBarLayout.shouldBlur(editing: editing != nil, dragging: GlassBarDrag.shared.id != nil) {
                    blurs += 1
                }
            }
            .modifier(GlassBarDrop())
            // Lifts while customized, outside the drop target so the pointer
            // and the buttons' frames scale together.
            .scaleEffect(GlassLiquidBarLayout.lift(editing: editing != nil, animates: motion.morph != nil))
            .animation(motion.morph, value: editing != nil)
        }
    }

    @State private var blurs = 0

    @Environment(\.glassBarEditing) private var editing
    @Environment(\.glassScriptedPress) private var scripted

    /// A button leaving now is being taken off the bar: customizing, and no
    /// drag running (while one runs, buttons only regroup around the gap).
    /// A removal uses the look the button had just before, so the owner
    /// removes it after the drag has ended (FilesToolbarEditor's palette).
    private var removes: Bool {
        GlassLiquidBarLayout.dissolves(editing: editing != nil, dragging: GlassBarDrag.shared.id != nil)
    }

    /// Apple's melting: one glass piece per button in a GlassEffectContainer.
    private var systemBar: some View {
        GlassGroup(spacing: 4) {
            HStack(spacing: GlassTuning.groupGap) {
                // One piece of glass per group (as iOS draws a group), held and
                // stretched as a whole; it keeps its identity by its first button.
                ForEach(groups, id: \.first?.id) { group in
                    if group.count == 1, let space = group.first, space.isSpacer {
                        spacer(space)
                    } else {
                        HStack(spacing: 0) {
                            ForEach(group) { slot in
                                GlassBarSlotButton(slot: slot, height: height)
                                    .transition(removes ? .glassDissolve : .glassBlur.combined(with: .opacity))
                                    .disabled(!slot.isEnabled)
                                    .opacity(slot.isEnabled ? 1 : 0.4)
                                    .help(slot.help)
                                    .accessibilityLabel(slot.help)
                                    .modifier(GlassBarEditable(slot: slot))
                            }
                        }
                        .padding(.horizontal, group.count > 1 ? GlassTuning.groupPadding : 0)
                        // While customizing, buttons are dragged, not pressed.
                        .glassPressSurface(
                            Capsule(), ids: Set(group.map(\.id)), identity: group.first?.id ?? "", in: namespace,
                            tracksPointer: editing == nil, compact: true
                        )
                        // A lone button taken off goes with its glass.
                        .transition(removes ? .glassDissolve : .opacity)
                    }
                }
            }
        }
    }

    /// A space: a gap, outlined while customizing.
    @ViewBuilder
    private func spacer(_ slot: GlassBarSlot) -> some View {
        Group {
            if editing != nil {
                GlassBarSpacer(width: slot.width, height: height)
            } else {
                Color.clear.frame(width: slot.width, height: height)
            }
        }
        .help(slot.help)
        .modifier(GlassBarEditable(slot: slot))
        #if DEBUG
            .glassDebugProbe(slot.id)
        #endif
        // A space as narrow as the gap sits in it: the gaps on both sides
        // overlap it, so customizing does not widen the bar.
        .padding(.horizontal, editing != nil && slot.width <= GlassTuning.spaceWidth ? -GlassTuning.groupGap : 0)
        .transition(.opacity)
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
            .overlay {
                if slot.isSpacer, isEditing { GlassBarSpacer(width: slot.width, height: height) }
            }
            .transition(
                GlassLiquidBarLayout.dissolves(editing: isEditing, dragging: GlassBarDrag.shared.id != nil)
                    ? .glassDissolve : .opacity.combined(with: .scale(scale: 0.6))
            )
            .modifier(GlassBarEditable(slot: slot))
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
        GlassLiquidBarLayout.totalWidth(groups: groups)
    }

    /// Each visible button's resting place, then swollen and stretched if held.
    private var placements: [String: CGRect] {
        GlassLiquidBarLayout.placements(
            groups: groups, height: height, margin: margin, pressedID: press?.id, drag: press?.drag ?? .zero)
    }

    /// Where a button sits when nothing is held.
    private func restingCenter(_ id: String) -> CGPoint? {
        GlassLiquidBarLayout.restingCenter(id, groups: groups, height: height, margin: margin)
    }

    /// The stretch toward the drag, in points.
    private var stretch: CGSize {
        guard let drag = press?.drag, pressStyle != .system else { return .zero }
        return GlassStretchShape.stretch(drag, height: height)
    }

    private func heldShape(_ width: CGFloat) -> GlassStretchShape {
        .held(size: CGSize(width: width, height: height), drag: press?.drag ?? .zero)
    }

    /// The shapes the mask melts: buttons in one group overlap so they read as
    /// one capsule; a button not shown collapses into its left neighbor.
    private func meltRects(_ placed: [String: CGRect]) -> [CGRect] {
        GlassLiquidBarLayout.meltRects(
            universe: universe, groups: groups, placed: placed, height: height, margin: margin)
    }
}

enum GlassLiquidBarLayout {
    static func layoutKey(for groups: [[GlassBarSlot]]) -> [[String]] {
        groups.map { $0.map { "\($0.id)@\(Int($0.width))" } }
    }

    static func shouldBlur(editing: Bool, dragging: Bool) -> Bool {
        !editing && !dragging
    }

    /// Whether a button leaving the bar melts away (taken off) rather than
    /// fading (regrouping under a drag, or the bar's contents changing).
    static func dissolves(editing: Bool, dragging: Bool) -> Bool {
        editing && !dragging
    }

    /// The bar's scale: lifted while customized, unless motion is reduced.
    static func lift(editing: Bool, animates: Bool) -> CGFloat {
        editing && animates ? GlassTuning.editLift : 1
    }

    static func totalWidth(groups: [[GlassBarSlot]]) -> CGFloat {
        let widths = groups.map { $0.reduce(0) { $0 + $1.width } }
        return widths.reduce(0, +) + GlassTuning.groupGap * CGFloat(max(groups.count - 1, 0))
    }

    static func placements(
        groups: [[GlassBarSlot]], height: CGFloat, margin: CGFloat, pressedID: String? = nil,
        drag: CGSize = .zero
    ) -> [String: CGRect] {
        var result: [String: CGRect] = [:]
        var left = margin
        for group in groups {
            for slot in group {
                var rect = CGRect(x: left, y: margin, width: slot.width, height: height)
                if pressedID == slot.id {
                    rect = GlassStretchShape.held(size: CGSize(width: slot.width, height: height), drag: drag)
                        .applied(to: rect)
                }
                result[slot.id] = rect
                left += slot.width
            }
            left += GlassTuning.groupGap
        }
        return result
    }

    static func restingCenter(
        _ id: String, groups: [[GlassBarSlot]], height: CGFloat, margin: CGFloat
    ) -> CGPoint? {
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

    static func meltRects(
        universe: [String], groups: [[GlassBarSlot]], placed: [String: CGRect], height: CGFloat, margin: CGFloat
    ) -> [CGRect] {
        let overlap = height * 0.45
        var groupOf: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for slot in group where !slot.isSpacer { groupOf[slot.id] = index }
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
