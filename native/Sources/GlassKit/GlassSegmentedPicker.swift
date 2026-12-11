// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The picker's coordinate space. Outside the generic type so a Sendable
/// geometry closure can read it without capturing `GlassSegmentedPicker<Value>.Type`.
private let glassSegmentedPickerSpace = "GlassSegmentedPicker"

/// How a GlassSegmentedPicker draws.
public enum GlassSegmentedPickerStyle: String, Sendable, CaseIterable {
    /// GlassKit's own strip with a sliding, stretching thumb of glass.
    case glassKit
    /// The system's segmented control, with the refraction and sliding
    /// selection macOS 26 gives it. Where Liquid Glass is not drawn (macOS 15,
    /// or a forced fallback) it falls back to `glassKit`.
    case system

    /// The style actually drawn for `requested` under `appearance`.
    public static func resolved(
        _ requested: GlassSegmentedPickerStyle, appearance: GlassAppearance
    ) -> GlassSegmentedPickerStyle {
        requested == .system && !appearance.usesLiquidGlass ? .glassKit : requested
    }
}

extension EnvironmentValues {
    /// The style GlassSegmentedPickers use unless one is passed to the picker.
    /// GlassKit's own strip: the system control only gets Liquid Glass inside a window toolbar
    /// (in content it draws an accent fill and separators), so toolbars use the system Picker.
    @Entry public var glassSegmentedPickerStyle: GlassSegmentedPickerStyle = .glassKit
}

/// Segments on a strip of glass with one piece of glass, apart from the
/// segments, that slides and stretches to the chosen one. Moving a single view
/// keeps Liquid Glass continuous; handing it from segment to segment would
/// make it vanish and reappear.
public struct GlassSegmentedPicker<Value: Hashable>: View {
    private let options: [Value]
    @Binding private var selection: Value
    private let title: (Value) -> String
    private let symbol: ((Value) -> String)?
    let showsTitles: Bool
    /// The style passed to this picker; nil follows the environment.
    private let style: GlassSegmentedPickerStyle?
    @Environment(\.glassSegmentedPickerStyle) private var environmentStyle
    @Environment(\.glassAppearance) private var appearance
    @State private var frames: [Value: CGRect] = [:]
    /// Where the pointer is while it is held down on the picker.
    @State private var pointer: CGPoint?
    /// The strip's size inside its padding (the thumb stays within it).
    @State var track = CGSize.zero
    /// True just after the selection changed, while the thumb slides.
    @State var isSliding = false
    @Environment(\.glassScriptedPress) private var outerPress

    /// With `showsTitles` false (and a `symbol`), segments show only their
    /// symbol; the title becomes the tooltip and the VoiceOver label.
    /// `style` overrides the environment's `glassSegmentedPickerStyle`.
    public init(
        _ options: [Value], selection: Binding<Value>, title: @escaping (Value) -> String,
        symbol: ((Value) -> String)? = nil, showsTitles: Bool = true,
        style: GlassSegmentedPickerStyle? = nil
    ) {
        self.options = options
        self._selection = selection
        self.title = title
        self.symbol = symbol
        self.showsTitles = showsTitles || symbol == nil
        self.style = style
    }

    public var body: some View {
        switch GlassSegmentedPickerStyle.resolved(style ?? environmentStyle, appearance: appearance) {
        case .system: systemPicker
        case .glassKit: glassKitPicker
        }
    }

    /// The system's segmented control with the same options, titles and symbols.
    private var systemPicker: some View {
        Picker(selection: $selection) {
            ForEach(options, id: \.self) { option in
                systemLabel(option)
                    .help(showsTitles ? "" : title(option))
                    .accessibilityLabel(title(option))
                    .tag(option)
            }
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private func systemLabel(_ option: Value) -> some View {
        if let symbol, showsTitles {
            Label(title(option), systemImage: symbol(option))
        } else if let symbol {
            Image(systemName: symbol(option))
        } else {
            Text(title(option))
        }
    }

    private var glassKitPicker: some View {
        GlassMotionReader { motion in
            GlassGroup(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    if let frame = frames[selection] {
                        Color.clear
                            .glassPressSurface(
                                Capsule(), tint: .white.opacity(0.18), ids: [Self.thumb], tracksPointer: false,
                                limits: limits(for: frame)
                            )
                            .environment(\.glassScriptedPress, thumbPress(on: frame))
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .onGeometryChange(for: CGRect.self) {
                                $0.frame(in: .global)
                            } action: {
                                GlassDebug.log(tag("thumb.laidOut"), GlassDebug.rect($0))
                            }
                            .animation(motion.slide, value: selection)
                    }
                    HStack(spacing: 2) {
                        ForEach(options, id: \.self) { segment($0, motion: motion) }
                    }
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: {
                        track = $0
                    }
                }
                .coordinateSpace(.named(Self.space))
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    GlassDebug.log(tag("track"), GlassDebug.rect($0))
                }
                .task(id: selection) {
                    // While the thumb slides to a new segment it only swells;
                    // reaching toward the pointer too would carry it past the end.
                    isSliding = true
                    GlassDebug.log(tag("sliding"), "on selection=\(selection)")
                    try? await Task.sleep(for: .milliseconds(250))
                    isSliding = false
                    GlassDebug.log(tag("sliding"), "off")
                }
                .simultaneousGesture(thumbGesture(motion: motion))
                .padding(3)
                .glassSurface(Capsule())
            }
            .accessibilityElement(children: .contain)
        }
    }

    private static var space: String { glassSegmentedPickerSpace }
    /// The id a GlassScriptedPress uses to hold the thumb.
    public static var thumb: String { "GlassSegmentedPicker.thumb" }

    /// Holds the thumb while the pointer is down, reaching toward the pointer
    /// (iOS's tab bar): the thumb swells, stretches and follows the segment
    /// under the pointer.
    private func thumbPress(on frame: CGRect) -> GlassScriptedPress? {
        // A scripted press from outside (debug captures) holds the thumb too.
        guard let pointer else { return outerPress?.id == Self.thumb ? outerPress : nil }
        if isSliding { return GlassScriptedPress(id: Self.thumb) }
        return GlassScriptedPress(
            id: Self.thumb, drag: CGSize(width: pointer.x - frame.midX, height: pointer.y - frame.midY))
    }

    /// The thumb stays inside the strip: it may grow up to 1 pt into the
    /// strip's padding, and no further.
    func limits(for frame: CGRect) -> GlassStretchLimits {
        // While sliding, the thumb is somewhere between the old segment and
        // `frame` (the new one), so the room measured from `frame` does not
        // hold yet: allow 1 pt on every side.
        let slack: CGFloat = isSliding ? 0 : .infinity
        return GlassStretchLimits(
            top: max(min(frame.minY, slack) + 1, 0), leading: max(min(frame.minX, slack) + 1, 0),
            bottom: max(min(track.height - frame.maxY, slack) + 1, 0),
            trailing: max(min(track.width - frame.maxX, slack) + 1, 0))
    }

    private func thumbGesture(motion: GlassMotion) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                pointer = value.location
                let under = options.first { frames[$0]?.contains(value.location) == true }
                GlassDebug.log(
                    tag("pointer.changed"),
                    String(format: "at=(%.1f,%.1f) ", value.location.x, value.location.y)
                        + "under=\(under.map { "\($0)" } ?? "-") selection=\(selection) sliding=\(isSliding)")
                if let under, under != selection {
                    // In the same update as the new selection: the thumb is
                    // still at the old segment, so reaching from the new one
                    // toward the pointer would push it out of the strip.
                    isSliding = true
                    withAnimation(motion.slide) { selection = under }
                }
            }
            .onEnded { value in
                GlassDebug.log(
                    tag("pointer.ended"), String(format: "at=(%.1f,%.1f)", value.location.x, value.location.y))
                pointer = nil
            }
    }

    /// Debug-trace tag naming this picker by its first option.
    private func tag(_ event: String) -> String {
        "picker[\(options.first.map { "\($0)" } ?? "")] \(event)"
    }

    private func segment(_ option: Value, motion: GlassMotion) -> some View {
        let chosen = option == selection
        return Button {
            GlassDebug.log(tag("button"), "\(option)")
            if option != selection { isSliding = true }
            withAnimation(motion.slide) { selection = option }
        } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol(option)) }
                if showsTitles { Text(title(option)) }
            }
            .font(.callout.weight(chosen ? .semibold : .regular))
            .foregroundStyle(chosen ? .primary : .secondary)
            .padding(.horizontal, showsTitles ? 14 : 10)
            .padding(.vertical, 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(showsTitles ? "" : title(option))
        .accessibilityLabel(title(option))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(glassSegmentedPickerSpace))
        } action: {
            frames[option] = $0
        }
    }
}
