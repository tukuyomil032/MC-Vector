// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// How a GlassBreadcrumbBar draws its crumbs.
public enum GlassBreadcrumbLook: String, CaseIterable, Sendable {
    /// Each crumb is a small capsule of glass; neighbors melt together.
    case glass
    /// Plain text on the bar, as Finder's path bar; only the motion is glass.
    case plain
}

/// A breadcrumb path whose crumbs move like glass: going deeper pushes the new
/// crumbs in from the trailing edge one after another, going up draws the
/// crumbs that leave back into their parent. Every crumb is also a drop
/// target; the one under a drag swells as a held piece of glass does.
public struct GlassBreadcrumbBar<Label: View>: View {
    let path: [String]
    let look: GlassBreadcrumbLook
    let label: (_ depth: Int, _ title: String) -> Label
    let open: (_ depth: Int) -> Void
    let drop: (_ depth: Int, _ items: [String]) -> Bool

    @Environment(\.glassAppearance) private var appearance
    /// The path on screen before the change being drawn (for the stagger).
    @State private var shown: [String] = []
    @State private var targeted: Int?
    @Namespace private var namespace

    /// `path` runs from the root (depth 0) to the current folder. `drop`
    /// gets the dropped strings and the crumb's depth; it is not offered the
    /// current folder, which already holds what is being dragged.
    public init(
        path: [String], look: GlassBreadcrumbLook = .glass,
        open: @escaping (_ depth: Int) -> Void,
        drop: @escaping (_ depth: Int, _ items: [String]) -> Bool,
        @ViewBuilder label: @escaping (_ depth: Int, _ title: String) -> Label
    ) {
        self.path = path
        self.look = look
        self.open = open
        self.drop = drop
        self.label = label
    }

    public var body: some View {
        GlassMotionReader { motion in
            let change = GlassBreadcrumbChange(from: shown, to: path)
            GlassGroup(spacing: look == .glass ? GlassTuning.meltRadius : 0) {
                HStack(spacing: look == .glass ? 2 : 4) {
                    // Identified by the path down to them, so a crumb stays
                    // while its folders do and a new branch comes in fresh.
                    ForEach(path.indices.map { CrumbSlot(depth: $0, path: path) }) { slot in
                        crumb(depth: slot.depth, title: path[slot.depth], change: change, motion: motion)
                    }
                }
            }
            .animation(motion.morph, value: path)
            .animation(motion.press, value: targeted)
            .onChange(of: path, initial: true) { _, new in shown = new }
        }
    }

    private func crumb(depth: Int, title: String, change: GlassBreadcrumbChange, motion: GlassMotion)
        -> some View
    {
        let isCurrent = depth == path.count - 1
        let isTargeted = targeted == depth
        let entering = change.entering.firstIndex(of: depth) ?? 0
        let delay = GlassBreadcrumbChange.stagger(index: entering, among: change.entering.count)
        return HStack(spacing: 4) {
            if depth > 0 {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            Button {
                open(depth)
            } label: {
                label(depth, title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, look == .glass ? 8 : 0)
                    .padding(.vertical, look == .glass ? 2 : 0)
                    .background {
                        if look == .plain, isTargeted {
                            Capsule().fill(.tint.opacity(0.25)).padding(-GlassTuning.wideSwell)
                        }
                    }
                    .modifier(CrumbGlass(look: look, swell: isTargeted ? GlassTuning.wideSwell : 0))
                    .glassIdentity(GlassBreadcrumbChange.crumbID(depth: depth, in: path), in: namespace)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isCurrent ? .primary : .secondary)
            .scaleEffect(isTargeted && look == .plain ? 1.06 : 1)
        }
        // The current folder keeps its full name; the others shrink first.
        .layoutPriority(isCurrent ? 1 : 0)
        .transition(Self.transition(delay: delay, motion: motion))
        .dropDestination(for: String.self) { items, _ in
            guard !isCurrent else { return false }
            return drop(depth, items)
        } isTargeted: { over in
            if over, !isCurrent {
                targeted = depth
            } else if targeted == depth {
                targeted = nil
            }
        }
    }

    /// New crumbs push in from the trailing edge; leaving ones are drawn back
    /// into their parent on the leading side, together.
    static func transition(delay: Double, motion: GlassMotion) -> AnyTransition {
        let pushIn = AnyTransition.move(edge: .trailing).combined(with: .glassBlur).combined(with: .opacity)
        let absorb = AnyTransition.scale(scale: GlassTuning.removeScale, anchor: .leading)
            .combined(with: .glassBlur).combined(with: .opacity)
        return .asymmetric(
            insertion: pushIn.animation(motion.morph?.delay(delay)),
            removal: absorb)
    }
}

struct CrumbSlot: Identifiable {
    let depth: Int
    let id: String

    init(depth: Int, path: [String]) {
        self.depth = depth
        id = GlassBreadcrumbChange.crumbID(depth: depth, in: path)
    }
}

/// The glass under one crumb, grown by `swell` on each side while a drag is over it.
private struct CrumbGlass: ViewModifier {
    let look: GlassBreadcrumbLook
    let swell: CGFloat

    func body(content: Content) -> some View {
        if look == .glass {
            content
                .padding(.horizontal, swell)
                .padding(.vertical, swell / 2)
                .glassSurface(Capsule(), interactive: true)
                .padding(.horizontal, -swell)
                .padding(.vertical, -swell / 2)
        } else {
            content
        }
    }
}
