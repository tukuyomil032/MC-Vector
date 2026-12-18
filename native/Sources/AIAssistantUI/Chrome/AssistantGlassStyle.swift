// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): separated UI module; macOS 15 material fallback for the glass.
// Part of a modified version of Droppy Code (see NOTICE.md).
//
// Every Liquid Glass surface, glass button and glass group in AIAssistantKit goes through
// here, so a host app can draw its own glass. Without a provider the views keep Droppy
// Code's own `.glassEffect` look.

import AIAssistantCore
import SwiftUI

/// The outline a glass surface takes.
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
@MainActor
public protocol AssistantGlassProvider {
    func surface(_ content: AnyView, _ request: AssistantGlassRequest) -> AnyView
    func button(_ content: AnyView, prominent: Bool) -> AnyView
    func group(spacing: CGFloat, _ content: AnyView) -> AnyView
}

/// Which glass the kit draws: Droppy Code's own, or a host's.
public struct AssistantGlassStyle {
    public var provider: (any AssistantGlassProvider)?
    /// Draw the macOS 15 look even where Liquid Glass exists (UI Playground).
    public var forcesFallback: Bool

    public init(provider: (any AssistantGlassProvider)? = nil, forcesFallback: Bool = false) {
        self.provider = provider
        self.forcesFallback = forcesFallback
    }

    /// Whether real Liquid Glass is drawn.
    public var usesLiquidGlass: Bool {
        guard !forcesFallback else { return false }
        if #available(macOS 26, *) { return true }
        return false
    }

    public static let droppy = AssistantGlassStyle()
}

extension EnvironmentValues {
    @Entry public var assistantGlassStyle: AssistantGlassStyle = .droppy
}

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
struct AssistantGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.assistantGlassStyle) private var style

    var body: some View {
        if let provider = style.provider {
            provider.group(spacing: spacing, AnyView(content))
        } else if #available(macOS 26, *), style.usesLiquidGlass {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

private struct AssistantGlassSurface: ViewModifier {
    let request: AssistantGlassRequest
    @Environment(\.assistantGlassStyle) private var style

    func body(content: Content) -> some View {
        if let provider = style.provider {
            provider.surface(AnyView(content), request)
        } else if #available(macOS 26, *), style.usesLiquidGlass {
            content.glassEffect(glass, in: request.shape.shape)
        } else {
            // macOS 15: a material with a hairline edge, like GlassKit's fallback.
            let shape = request.shape.shape
            content
                .background(.regularMaterial, in: shape)
                .background(request.tint.map { AnyShapeStyle($0.opacity(0.35)) } ?? AnyShapeStyle(.clear), in: shape)
                .overlay(shape.stroke(.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
    }

    @available(macOS 26, *)
    private var glass: Glass {
        var glass = Glass.regular
        if let tint = request.tint { glass = glass.tint(tint) }
        return glass.interactive(request.interactive)
    }
}

private struct AssistantGlassButton: ViewModifier {
    let prominent: Bool
    @Environment(\.assistantGlassStyle) private var style

    func body(content: Content) -> some View {
        if let provider = style.provider {
            provider.button(AnyView(content), prominent: prominent)
        } else if #available(macOS 26, *), style.usesLiquidGlass {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}
