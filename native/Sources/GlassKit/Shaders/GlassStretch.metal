// SPDX-License-Identifier: GPL-3.0-or-later
//
// GlassKit's shaders. native/build.sh compiles this folder into
// Contents/Resources/GlassKit.metallib (SwiftPM excludes it), and
// GlassShaders.swift loads it from Bundle.main.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Bends a held piece's contents (not its glass) toward the drag. The center
// and both edges stay put; only the part between the center and the pulled
// edge is drawn out, like liquid. Near the edge, red and blue split a little
// apart, as glass splits light at its rim.
//   position: in the padded layer (GlassKit pads it by `pad` so nothing pulled
//             past the edge is cut off)
//   size:     the contents' size without the padding, in points
//   pad:      the transparent padding around the contents
//   pull:     how far to pull, in points (signed per axis)
//   chroma:   how far red and blue split at the very edge, in points
[[ stitchable ]] half4 glassStretch(
    float2 position, SwiftUI::Layer layer, float2 size, float pad, float2 pull, float chroma
) {
    float2 half_size = max(size * 0.5, float2(1.0));
    float2 center = float2(pad) + half_size;
    float2 unit = clamp((position - center) / half_size, -1.0, 1.0);

    // 0 at the center and at the far edges, 1 halfway toward the pulled edge.
    float2 toward = max(unit * sign(pull), float2(0.0));
    float2 along = 4.0 * toward * (1.0 - toward);
    // Bends less near the top and bottom (or left and right), like a capsule.
    float2 across = max(1.0 - unit.yx * unit.yx, float2(0.0));
    float2 source = position - pull * along * across;

    // The split grows toward the rim and points outward from the center.
    float rim = smoothstep(0.55, 1.0, length(unit));
    float2 outward = length(unit) > 0.001 ? normalize(unit) : float2(0.0);
    float2 split = outward * chroma * rim;

    half4 red = layer.sample(source - split);
    half4 green = layer.sample(source);
    half4 blue = layer.sample(source + split);
    return half4(red.r, green.g, blue.b, max(green.a, max(red.a, blue.a)));
}
