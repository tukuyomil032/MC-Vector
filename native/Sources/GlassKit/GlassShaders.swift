// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftUI

/// Whether the app shipped GlassKit's shaders (for debug tools).
public enum GlassShadersStatus {
    @MainActor public static var isAvailable: Bool { GlassShaders.isAvailable }
}

/// GlassKit's Metal shaders, compiled by build.sh into
/// Contents/Resources/GlassKit.metallib. Without the file (a build without the
/// Metal toolchain), the shader effects are skipped.
@MainActor
enum GlassShaders {
    private static let library: ShaderLibrary? = Bundle.main.url(
        forResource: "GlassKit", withExtension: "metallib"
    ).map { ShaderLibrary(url: $0) }

    static var isAvailable: Bool { library != nil }

    /// Pulls the contents toward the drag and splits their colors at the rim
    /// (Shaders/GlassStretch.metal). `size` is without the padding `pad`.
    static func stretch(size: CGSize, pad: CGFloat, pull: CGSize, chroma: CGFloat) -> Shader? {
        library?.glassStretch(
            .float2(Float(size.width), Float(size.height)),
            .float(Float(pad)),
            .float2(Float(pull.width), Float(pull.height)),
            .float(Float(chroma)))
    }
}

/// The Metal stretch on a held piece (GlassPressStyle.shader). The view is
/// padded first, so neither the glass grown past the resting frame nor what is
/// pulled past the edge is cut off.
struct GlassContentShader: ViewModifier {
    /// False leaves the view without a layer at all (a layer effect, even a
    /// disabled one, draws its view on its own layer).
    var isApplied = true
    let isOn: Bool
    /// The stretch toward the drag, in points (GlassStretchShape.stretch).
    let stretch: CGSize
    @State private var size = CGSize.zero

    private static var pad: CGFloat {
        GlassTuning.sideReach + GlassTuning.contentPull + GlassTuning.chroma + 2
    }

    static func clampedPull(_ stretch: CGSize) -> CGSize {
        let limit = GlassTuning.contentPull
        return CGSize(
            width: max(-limit, min(limit, stretch.width)),
            height: max(-limit, min(limit, stretch.height)))
    }

    func body(content: Content) -> some View {
        if isApplied {
            shaded(content)
        } else {
            content
        }
    }

    @ViewBuilder
    private func shaded(_ content: Content) -> some View {
        let pull = Self.clampedPull(stretch)
        let shader = GlassShaders.stretch(
            size: size, pad: Self.pad, pull: pull, chroma: isOn ? GlassTuning.chroma : 0)
        if let shader {
            content
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    size = $0
                }
                .padding(Self.pad)
                .layerEffect(shader, maxSampleOffset: CGSize(width: Self.pad, height: Self.pad), isEnabled: isOn)
                .padding(-Self.pad)
        } else {
            content
        }
    }
}
