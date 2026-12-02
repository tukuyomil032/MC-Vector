// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Where a dragged button lands relative to the button under the pointer.
public enum GlassDropPlacement: Sendable {
    /// The left part: before it.
    case before
    /// The middle: onto it, joining its group.
    case onto
    /// The right part: after it.
    case after
    /// The middle of a space: a group of its own between two spaces.
    case alone
}

/// What a drag over a bar would do if dropped now.
public struct GlassBarHover: Equatable, Sendable {
    public var dragged: String
    public var target: String
    public var placement: GlassDropPlacement

    public init(dragged: String, target: String, placement: GlassDropPlacement) {
        self.dragged = dragged
        self.target = target
        self.placement = placement
    }
}

/// Turns a liquid bar into its own customization mode (like a toolbar while
/// Customize Toolbar is open): buttons are dragged instead of pressed. While
/// a drag is over the bar it reports `hover`, so the owner can lay the bar
/// out as it would be after the drop (the buttons part and the dragged one
/// shows in the gap); `drop` then makes it so.
public struct GlassBarEditing: Sendable {
    public var hover: @MainActor @Sendable (GlassBarHover?) -> Void
    public var drop: @MainActor @Sendable (GlassBarHover) -> Void

    public init(
        hover: @escaping @MainActor @Sendable (GlassBarHover?) -> Void,
        drop: @escaping @MainActor @Sendable (GlassBarHover) -> Void
    ) {
        self.hover = hover
        self.drop = drop
    }
}

/// The button being dragged in a customization, from a bar or a palette.
///
/// AppKit runs a drag in its own loop and never hands the mouse-up to the
/// view the drag started from, and SwiftUI tells nobody when a drag ends
/// outside a drop target, so the end is seen by polling the mouse buttons.
@MainActor
@Observable
public final class GlassBarDrag {
    public static let shared = GlassBarDrag()

    /// The id being dragged, nil when no drag is running.
    public private(set) var id: String?
    @ObservationIgnored private var timer: Timer?
    /// The button that landed last, and a count that goes up with each
    /// landing, so it clears out of a blur where it was dropped.
    public private(set) var landing: (id: String, count: Int, at: Date) = ("", 0, .distantPast)

    /// `id` was dropped onto a bar.
    public func landed(_ id: String) {
        landing = (id, landing.count + 1, Date())
    }

    /// Starts a drag of `id`; returns the item provider for `onDrag`.
    public func begin(_ id: String) -> NSItemProvider {
        self.id = id
        GlassDebug.log("bar.drag", "begin id=\(id)")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
                // The button can come up before the drop is delivered (a trace
                // ended the drag first, so the drop no longer knew what landed):
                // a drop ends it itself; this only catches a drag dropped nowhere.
                GlassBarDrag.shared.timer?.invalidate()
                GlassBarDrag.shared.timer = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    if GlassBarDrag.shared.id == id { GlassBarDrag.shared.end() }
                }
            }
        }
        return NSItemProvider(object: id as NSString)
    }

    /// Ends the drag: called by the drop that took it, or after a drag
    /// dropped nowhere.
    public func end() {
        timer?.invalidate()
        timer = nil
        guard id != nil else { return }
        GlassDebug.log("bar.drag", "end id=\(id ?? "")")
        id = nil
        NotificationCenter.default.post(name: Self.didEnd, object: nil)
    }

    /// Posted when a drag ends, dropped or not.
    public static let didEnd = Notification.Name("GlassBarDrag.didEnd")
}

extension View {
    /// Makes this a button the user can drag into (or out of) a liquid bar
    /// being customized; `preview` follows the pointer.
    public func glassBarDraggable(_ id: String, @ViewBuilder preview: () -> some View) -> some View {
        onDrag({ GlassBarDrag.shared.begin(id) }, preview: preview)
    }
}

/// A drag preview: the button's icon on a round piece, its name under it.
public struct GlassBarDragPreview<Icon: View>: View {
    let title: String?
    let icon: Icon

    public init(title: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.icon = icon()
    }

    public var body: some View {
        VStack(spacing: 4) {
            icon
                .font(.system(size: 16))
                .frame(width: 36, height: 36)
                // A drag image is a snapshot, which cannot hold live glass.
                .background(Circle().fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(Circle().strokeBorder(.white.opacity(0.18)))
            if let title {
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(4)
    }
}

// MARK: Inside the bar

/// A customizable button's place in the bar, for finding the drop target.
struct GlassBarFrame: Equatable {
    var rect: CGRect
    var isSpacer: Bool
    var isDropTarget: Bool
}

struct GlassBarFrames: PreferenceKey {
    static let defaultValue: [String: GlassBarFrame] = [:]
    static func reduce(value: inout [String: GlassBarFrame], nextValue: () -> [String: GlassBarFrame]) {
        value.merge(nextValue()) { $1 }
    }
}

/// While the bar is being customized: the button can be dragged, reports
/// its frame, and the one being dragged shows faded where it would land.
struct GlassBarEditable: ViewModifier {
    let slot: GlassBarSlot
    @Environment(\.glassBarEditing) private var editing

    func body(content: Content) -> some View {
        if editing != nil {
            content
                .opacity(GlassBarDrag.shared.id == slot.id ? 0.45 : 1)
                .modifier(GlassBarLanding(id: slot.id))
                .contentShape(Capsule())
                .glassBarDraggable(slot.id) {
                    if slot.isSpacer {
                        GlassBarSpacer(width: slot.width, height: 30)
                    } else {
                        GlassBarDragPreview { slot.label }
                    }
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: GlassBarFrames.self,
                            value: [
                                slot.id: GlassBarFrame(
                                    rect: proxy.frame(in: .named(GlassBarDrop.space)), isSpacer: slot.isSpacer,
                                    isDropTarget: slot.isDropTarget)
                            ])
                    }
                }
        } else {
            content
        }
    }
}

/// The dropped button clears out of a blur, from the faded preview it was
/// shown as while dragged to full strength.
private struct GlassBarLanding: ViewModifier {
    let id: String
    @Environment(\.glassAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Look {
        var blur: CGFloat = 0
        var opacity: Double = 1
    }

    /// How blurred a dropped button starts: enough to read as a haze around
    /// a 16 pt icon without hiding it.
    private static let landingBlur: CGFloat = 4

    /// Only this button's own landings, so another landing leaves it alone.
    @State private var landings = 0

    func body(content: Content) -> some View {
        if GlassMotion(appearance: appearance, systemReducesMotion: reduceMotion).morph == nil {
            content
        } else {
            content.keyframeAnimator(initialValue: Look(), trigger: landings) { content, look in
                content.blur(radius: look.blur).opacity(look.opacity)
            } keyframes: { _ in
                // Starts clearing at once: the bar's 9 pt, held, hid a lone
                // icon for 0.15 s in a recording, so it looked gone, not blurred.
                KeyframeTrack(\.blur) {
                    LinearKeyframe(Self.landingBlur, duration: 0.01)
                    CubicKeyframe(0, duration: 0.32 * appearance.slowdown)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0.45, duration: 0.01)
                    CubicKeyframe(1, duration: 0.3 * appearance.slowdown)
                }
            }
            .onChange(of: GlassBarDrag.shared.landing.count) { clear() }
            // A drop that starts a group draws the button anew.
            .onAppear {
                if -GlassBarDrag.shared.landing.at.timeIntervalSinceNow < 0.3 { clear() }
            }
        }
    }

    private func clear() {
        let landing = GlassBarDrag.shared.landing
        guard landing.id == id, landings != landing.count else { return }
        GlassDebug.log("bar.drop", "landed blur id=\(id)")
        landings = landing.count
    }
}

/// A space in the bar while customizing: a thin upright line, as Finder
/// draws one, in a slot as wide as `width`.
public struct GlassBarSpacer: View {
    let width: CGFloat
    let height: CGFloat

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public var body: some View {
        Capsule()
            .fill(.secondary.opacity(0.7))
            .frame(width: 2, height: height * 0.6)
            .frame(width: width, height: height)
    }
}

/// The whole bar as one drop target: works out where the dragged button
/// would land from the pointer, reports it as it moves, drops it there.
struct GlassBarDrop: ViewModifier {
    static let space = "glassBarDrop"
    @Environment(\.glassBarEditing) private var editing
    @State private var frames: [String: GlassBarFrame] = [:]
    @State private var hover: GlassBarHover?

    func body(content: Content) -> some View {
        if let editing {
            content
                .coordinateSpace(.named(Self.space))
                .onPreferenceChange(GlassBarFrames.self) { frames = $0 }
                .onDrop(
                    of: [.utf8PlainText, .plainText],
                    delegate: Delegate(
                        frames: frames, hover: $hover,
                        report: { editing.hover($0) },
                        drop: { editing.drop($0) })
                )
                .onReceive(NotificationCenter.default.publisher(for: GlassBarDrag.didEnd)) { _ in
                    if hover != nil {
                        hover = nil
                        editing.hover(nil)
                    }
                }
        } else {
            content
        }
    }

    struct Delegate: DropDelegate {
        let frames: [String: GlassBarFrame]
        @Binding var hover: GlassBarHover?
        let report: @MainActor (GlassBarHover?) -> Void
        let drop: @MainActor (GlassBarHover) -> Void

        func dropEntered(info: DropInfo) { update(info) }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            update(info)
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) {
            guard hover != nil else { return }
            GlassDebug.log("bar.drop", "exited")
            hover = nil
            MainActor.assumeIsolated { report(nil) }
        }

        func performDrop(info: DropInfo) -> Bool {
            guard let landing = hover else {
                GlassDebug.log("bar.drop", "drop with no landing")
                MainActor.assumeIsolated { GlassBarDrag.shared.end() }
                return false
            }
            GlassDebug.log(
                "bar.drop", "drop dragged=\(landing.dragged) target=\(landing.target) at=\(landing.placement)")
            hover = nil
            MainActor.assumeIsolated {
                drop(landing)
                report(nil)
                GlassBarDrag.shared.landed(landing.dragged)
                GlassBarDrag.shared.end()
            }
            return true
        }

        /// Over another button: before it (left part), after it (right part)
        /// or onto it (the middle), always joining its group. Over a space:
        /// the end of the group on its left, the start of the one on its
        /// right, or (the middle) a group of its own. A space reaches over the
        /// groups' padding, so the whole gap between two groups is its.
        /// Over the dragged button itself (shown where it would land), or
        /// nowhere, nothing changes, so the gap stays put while the buttons
        /// part around it.
        private func update(_ info: DropInfo) {
            guard let dragged = MainActor.assumeIsolated({ GlassBarDrag.shared.id }) else { return }
            guard let next = Self.resolveHover(dragged: dragged, pointerX: info.location.x, frames: frames) else {
                return
            }
            guard next != hover else { return }
            GlassDebug.log("bar.drop", "hover dragged=\(dragged) target=\(next.target) at=\(next.placement)")
            hover = next
            MainActor.assumeIsolated { report(next) }
        }

        static func resolveHover(dragged: String, pointerX: CGFloat, frames: [String: GlassBarFrame]) -> GlassBarHover?
        {
            func reach(_ frame: GlassBarFrame) -> CGRect {
                frame.isSpacer ? frame.rect.insetBy(dx: -GlassTuning.groupPadding, dy: 0) : frame.rect
            }
            let under = frames.filter { reach($0.value).minX <= pointerX && pointerX < reach($0.value).maxX }
            guard
                let (id, frame) = under.first(where: { $0.value.isSpacer }) ?? under.first,
                id != dragged, frame.isDropTarget
            else { return nil }
            let rect = reach(frame)
            let share = (pointerX - rect.minX) / max(rect.width, 1)
            let placement: GlassDropPlacement =
                frame.isSpacer
                ? (share < 0.3 ? .before : share > 0.7 ? .after : .alone)
                : share < 0.3 ? .before : share > 0.7 ? .after : .onto
            return GlassBarHover(dragged: dragged, target: id, placement: placement)
        }
    }
}
