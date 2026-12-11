import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Load the retained Genie shader from bundled source. Not the original Droppy Code.
import AppKit
import Metal
import OSLog
import SwiftUI

/// Archived rows fly into the window's bottom-left corner with a genie effect.
///
/// The row is rendered once into a flat image, and that image is what flies: a small GPU
/// distortion over one layer for about half a second, with nothing left running afterwards.
@available(macOS 26, *)
@MainActor
@Observable
final class GenieAnimator {
    static let shared = GenieAnimator()
    nonisolated static let coordinateSpace = "droppy-code-window"
    nonisolated static let duration: Double = 0.58

    struct Flight: Identifiable {
        let id = UUID()
        let image: NSImage
        let frame: CGRect
        /// Where the flight lands, in the layer's coordinates; nil flies to the archive corner.
        var target: CGPoint?
        /// Played backwards: the ghost comes out of the target and settles into `frame`.
        var isArrival = false
    }

    private(set) var flights: [Flight] = []

    /// A surface that changes shape on its way between two places: a rounded rectangle whose
    /// frame and corner radius run from one to the other, as one geometry. A panel can
    /// grow out of its button this way and shrink back into it.
    struct Morph: Identifiable {
        let id = UUID()
        let from: CGRect
        let fromRadius: CGFloat
        let to: CGRect
        let toRadius: CGFloat
        /// How long the surface takes to fade in at the start, over what it is replacing.
        let fadeIn: Double
        /// How long the surface holds its first shape before it sets off, so a fade-in can
        /// finish over the thing it stands in for.
        let holdsFor: Double
        /// The surface, drawn for the corner radius it has at that moment.
        let surface: (CGFloat) -> AnyView
    }

    private(set) var morphs: [Morph] = []

    /// How long a morph takes to change shape, not counting its hold at the start.
    nonisolated static let morphDuration: Double = 0.5
    /// The surface's crossfade at either end, with what it stands in for.
    nonisolated static let morphCrossfade: Double = 0.12
    static var morphAnimation: Animation { .smooth(duration: morphDuration) }

    /// Morphs a surface from one frame and corner radius to another, both in the layer's
    /// coordinates. Returns false when nothing moves (reduced motion, or nothing to draw),
    /// so the caller can show the real thing instead.
    @discardableResult
    func morph<Surface: View>(
        from: CGRect, radius fromRadius: CGFloat,
        to: CGRect, radius toRadius: CGFloat,
        fadeIn: Double = 0, holdsFor: Double = 0,
        @ViewBuilder surface: @escaping (CGFloat) -> Surface
    ) -> Bool {
        guard from.width > 1, from.height > 1, to.width > 1, to.height > 1,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return false }
        morphs.append(
            Morph(
                from: from, fromRadius: fromRadius, to: to, toRadius: toRadius,
                fadeIn: fadeIn, holdsFor: holdsFor, surface: { AnyView(surface($0)) }
            ))
        return true
    }

    func finishMorph(_ id: UUID) {
        morphs.removeAll { $0.id == id }
    }

    /// Flies a ghost of a row from `frame`. The ghost draws exactly what `ghost`
    /// returns, so pass the row as it looks — background included — and the row
    /// hands over to it without a visible change. Arriving, the ghost flies the other
    /// way: out of `target` and into `frame`. Returns false when nothing flies (reduced
    /// motion, or nothing to draw), so the caller can show the real thing instead.
    @discardableResult
    func launch<Ghost: View>(
        frame: CGRect, colorScheme: ColorScheme, target: CGPoint? = nil, arriving: Bool = false,
        @ViewBuilder ghost: () -> Ghost
    ) -> Bool {
        guard frame.width > 1, frame.height > 1,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return false }
        let renderer = ImageRenderer(
            content: GenieGhost(size: frame.size, content: ghost())
                .environment(\.colorScheme, colorScheme))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return false }
        flights.append(Flight(image: image, frame: frame, target: target, isArrival: arriving))
        return true
    }

    func finish(_ id: UUID) {
        flights.removeAll { $0.id == id }
    }
}

/// The flat stand-in a row becomes for its flight. It adds no fill of its own:
/// the ghost already carries the row's background, so a transparent row stays
/// transparent instead of flashing opaque when archiving starts.
@available(macOS 26, *)
private struct GenieGhost<Content: View>: View {
    let size: CGSize
    let content: Content

    var body: some View {
        content
            .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// The window-wide layer the flights draw in. It never takes clicks.
@available(macOS 26, *)
struct GenieLayer: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(GenieAnimator.shared.flights) { flight in
                    GenieFlightView(flight: flight, canvas: proxy.size)
                }
                ForEach(GenieAnimator.shared.morphs) { morph in
                    MorphView(morph: morph, canvas: proxy.size)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@available(macOS 26, *)
private struct GenieFlightView: View {
    let flight: GenieAnimator.Flight
    let canvas: CGSize

    @State private var hasStarted = false

    var body: some View {
        let target = flight.target ?? CGPoint(x: 24, y: canvas.height - 12)
        let frame = flight.frame
        // An arrival is the same flight run backwards: all the way in at the start, and
        // out of the funnel into place by the end.
        let (start, end) = flight.isArrival ? (1.0, 0.0) : (0.0, 1.0)
        // How far a destination pixel can reach for its source: the shader maps the
        // funnel's pixels back into the row's frame, so the row's size plus its distance
        // to the neck bounds it. The offscreen pass the effect rasterizes is padded by
        // this on every side; the whole canvas padded it by the whole window.
        let reach = CGSize(
            width: abs(target.x - frame.midX) + frame.width,
            height: abs(target.y - frame.midY) + frame.height
        )
        Image(nsImage: flight.image)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .keyframeAnimator(initialValue: start, trigger: hasStarted) { content, progress in
                content
                    .distortionEffect(
                        GenieShader.library.genie(
                            .float(progress),
                            .float4(frame.minX, frame.minY, frame.width, frame.height),
                            .float2(target.x, target.y)
                        ),
                        maxSampleOffset: reach
                    )
                    .opacity(progress > 0.9 ? max(0, (1 - progress) / 0.1) : 1)
            } keyframes: { _ in
                CubicKeyframe(end, duration: GenieAnimator.duration)
            }
            .onAppear { hasStarted = true }
            .task {
                // Removed just before the keyframes finish, so the flight never springs back.
                try? await Task.sleep(for: .seconds(GenieAnimator.duration - 0.03))
                GenieAnimator.shared.finish(flight.id)
            }
    }
}

/// SwiftPM processes `.metal` resources by copying their source into the module bundle. Compile
/// that source on the device once, serialize the Metal library into the caches directory, and
/// let SwiftUI create the stitchable shader from the resulting library.
@available(macOS 26, *)
@MainActor
private enum GenieShader {
    static let library = loadLibrary()

    private static let logger = Logger(subsystem: "AIAssistantKit", category: "GenieShader")

    private static func loadLibrary() -> ShaderLibrary {
        guard let sourceURL = AssistantResources.bundle.url(forResource: "Genie", withExtension: "metal"),
            let source = try? String(contentsOf: sourceURL, encoding: .utf8),
            let device = MTLCreateSystemDefaultDevice()
        else {
            logger.error("Genie shader source or Metal device is unavailable; trying the module shader library")
            return .bundle(.module)
        }

        let sourceKey = source.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIAssistantKit/Shaders", isDirectory: true)
        let libraryURL = cacheDirectory.appendingPathComponent("Genie-\(sourceKey).metallib")
        if FileManager.default.fileExists(atPath: libraryURL.path) {
            return ShaderLibrary(url: libraryURL)
        }

        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let options = MTLCompileOptions()
            options.libraryType = .dynamic
            options.installName = libraryURL.path
            let metalLibrary = try device.makeLibrary(source: source, options: options)
            let dynamicLibrary = try device.makeDynamicLibrary(library: metalLibrary)
            try dynamicLibrary.serialize(to: libraryURL)
            return ShaderLibrary(url: libraryURL)
        } catch {
            logger.error(
                "Unable to compile the Genie shader at runtime: \(error.localizedDescription, privacy: .public)")
            return .bundle(.module)
        }
    }
}

/// One surface on its way between two shapes: its frame and corner radius animate as one,
/// so it reads as a single thing growing or shrinking rather than two views swapped. It
/// fades in over what it replaces, holds while that finishes, changes shape, and fades
/// out over the last stretch so the real thing can take over underneath.
@available(macOS 26, *)
private struct MorphView: View {
    let morph: GenieAnimator.Morph
    let canvas: CGSize

    @State private var hasStarted = false
    @State private var hasLanded = false
    @State private var isFading = false

    var body: some View {
        let frame = hasLanded ? morph.to : morph.from
        let radius = hasLanded ? morph.toRadius : morph.fromRadius
        morph.surface(radius)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .animation(GenieAnimator.morphAnimation.delay(morph.holdsFor), value: hasLanded)
            .opacity(isFading ? 0 : 1)
            .animation(.easeOut(duration: GenieAnimator.morphCrossfade), value: isFading)
            .opacity(hasStarted || morph.fadeIn <= 0 ? 1 : 0)
            .animation(.easeOut(duration: morph.fadeIn), value: hasStarted)
            .onAppear {
                hasStarted = true
                hasLanded = true
            }
            .task {
                let lands = morph.holdsFor + GenieAnimator.morphDuration
                try? await Task.sleep(for: .seconds(lands - GenieAnimator.morphCrossfade))
                isFading = true
                try? await Task.sleep(for: .seconds(GenieAnimator.morphCrossfade + 0.05))
                GenieAnimator.shared.finishMorph(morph.id)
            }
    }
}
