// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability.
// Part of a modified version of Droppy Code (see NOTICE.md).
//
// Every Liquid Glass surface, glass button and glass group in AIAssistantKit goes through
// here, so a host app can draw its own glass. Without a provider the views keep Droppy
// Code's own `.glassEffect` look.

import AIAssistantCore
import SwiftUI

/// The outline a glass surface takes.
@available(macOS 26, *)
public enum AssistantGlassShape: Sendable, Hashable {
    case capsule
    case circle
    case rounded(CGFloat)
    /// Rounded on the top corners only (a tab that sits on the composer).
    case topRounded(CGFloat)

    public var shape: AnyShape {
        switch self {
        case .capsule: AnyShape(Capsule(style: .continuous))
        case .circle: AnyShape(Circle())
        case .rounded(let radius): AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        case .topRounded(let radius):
            AnyShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
        }
    }
}

/// One glass surface the kit asks for.
@available(macOS 26, *)
public struct AssistantGlassRequest: Sendable {
    public var shape: AssistantGlassShape
    public var tint: Color?
    /// Whether the glass answers a press (buttons) or stays still (fields, cards, panels).
    public var interactive: Bool

    public init(shape: AssistantGlassShape, tint: Color? = nil, interactive: Bool = false) {
        self.shape = shape
        self.tint = tint
        self.interactive = interactive
    }
}

/// Draws the kit's glass. The lab's GlassKit adapter conforms to this.
@available(macOS 26, *)
@MainActor
public protocol AssistantGlassProvider {
    func surface(_ content: AnyView, _ request: AssistantGlassRequest) -> AnyView
    func button(_ content: AnyView, prominent: Bool) -> AnyView
    func group(spacing: CGFloat, _ content: AnyView) -> AnyView
}

/// Which glass the kit draws: Droppy Code's own, or a host's.
@available(macOS 26, *)
public struct AssistantGlassStyle {
    public var provider: (any AssistantGlassProvider)?

    public init(provider: (any AssistantGlassProvider)? = nil) {
        self.provider = provider
    }

    public static let droppy = AssistantGlassStyle()
}

@available(macOS 26, *)
extension EnvironmentValues {
    @Entry public var assistantGlassStyle: AssistantGlassStyle = .droppy
}

@available(macOS 26, *)
extension View {
    /// A glass surface in `shape`, through the host's provider when there is one.
    func assistantGlass(
        _ shape: AssistantGlassShape, tint: Color? = nil, interactive: Bool = false
    ) -> some View {
        modifier(
            AssistantGlassSurface(request: AssistantGlassRequest(shape: shape, tint: tint, interactive: interactive)))
    }

    /// `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`, or the host's glass button.
    func assistantGlassButton(prominent: Bool = false) -> some View {
        modifier(AssistantGlassButton(prominent: prominent))
    }
}

/// `GlassEffectContainer`, or the host's glass group.
@available(macOS 26, *)
struct AssistantGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.assistantGlassStyle) private var style

    var body: some View {
        if let provider = style.provider {
            provider.group(spacing: spacing, AnyView(content))
        } else {
            GlassEffectContainer(spacing: spacing) { content }
        }
    }
}

@available(macOS 26, *)
private struct AssistantGlassSurface: ViewModifier {
    let request: AssistantGlassRequest
    @Environment(\.assistantGlassStyle) private var style

    func body(content: Content) -> some View {
        if let provider = style.provider {
            provider.surface(AnyView(content), request)
        } else {
            content.glassEffect(glass, in: request.shape.shape)
        }
    }

    private var glass: Glass {
        var glass = Glass.regular
        if let tint = request.tint { glass = glass.tint(tint) }
        return glass.interactive(request.interactive)
    }
}

@available(macOS 26, *)
private struct AssistantGlassButton: ViewModifier {
    let prominent: Bool
    @Environment(\.assistantGlassStyle) private var style

    func body(content: Content) -> some View {
        if let provider = style.provider {
            provider.button(AnyView(content), prominent: prominent)
        } else if prominent {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.glass)
        }
    }
}
