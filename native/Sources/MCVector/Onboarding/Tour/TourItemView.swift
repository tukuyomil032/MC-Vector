// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import AppKit
import FilesKit
import SwiftUI

/// The picture of something that belongs to the app, as the app draws it.
struct TourItemView: View {
    let item: TourItem
    let size: CGFloat
    var markStyle = AssistantMarkStyle.gradient

    var body: some View {
        switch item {
        case .appIcon:
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: size, height: size)
        case .plugin: tile("puzzlepiece.extension.fill", [.blue, .indigo])
        case .archive: tile("archivebox.fill", [.orange, .pink])
        case .pluginsFolder:
            FileIconView(name: "plugins", isDirectory: true, size: size, style: .color, icons: MinecraftIcons.resolver)
        case .configFile:
            FileIconView(
                name: "server.properties", isDirectory: false, size: size, style: .color,
                icons: MinecraftIcons.resolver)
        case .mark:
            if markStyle == .glassBadge { glassMark } else { AssistantMark(style: markStyle, size: size) }
        }
    }

    /// The glass mark as a picture. The tour's pages turn in space, and there macOS draws real
    /// glass as a gray disc, too large while it rotates.
    private var glassMark: some View {
        AssistantMark(style: .gradient, size: size * 0.58)
            .frame(width: size, height: size)
            .background {
                Circle().fill(
                    LinearGradient(
                        colors: [.white.opacity(0.26), .white.opacity(0.07), .white.opacity(0.15)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: size * 0.05).blur(radius: size * 0.04)
                    .clipShape(.circle)
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.85), .white.opacity(0.12), .white.opacity(0.5)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .shadow(color: .black.opacity(0.25), radius: size * 0.08, y: size * 0.04)
    }

    private func tile(_ symbol: String, _ colors: [Color]) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// Takes something of the page that leaves into the one that comes in: it rises out of the
/// middle while the pages turn, and drops into the new one.
struct TourCarriedItem: View {
    let flow: TourFlow
    let layout: TourLayout
    let markStyle: AssistantMarkStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Pose {
        var rise = 0.0
        var scale = 0.4
        var turn = 0.0
        var opacity = 0.0
    }

    var body: some View {
        let unit = layout.unit
        let way: Double = flow.movesForward ? 1 : -1
        ZStack {
            if let item = flow.carried, !reduceMotion {
                TourItemView(item: item, size: 112 * unit, markStyle: markStyle)
                    .shadow(color: .black.opacity(0.45), radius: 24 * unit, y: 14 * unit)
                    .keyframeAnimator(initialValue: Pose(), trigger: flow.steps) { view, pose in
                        view
                            .scaleEffect(pose.scale)
                            .rotation3DEffect(.degrees(pose.turn * way), axis: (0, 1, 0.12), perspective: 0.5)
                            .offset(y: -pose.rise * unit)
                            .opacity(pose.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(1, duration: 0.12)
                            LinearKeyframe(1, duration: 0.5)
                            LinearKeyframe(0, duration: 0.2)
                        }
                        KeyframeTrack(\.rise) {
                            CubicKeyframe(64, duration: 0.38)
                            CubicKeyframe(0, duration: 0.44)
                        }
                        KeyframeTrack(\.scale) {
                            CubicKeyframe(1.12, duration: 0.38)
                            CubicKeyframe(0.34, duration: 0.44)
                        }
                        KeyframeTrack(\.turn) {
                            CubicKeyframe(-18, duration: 0.2)
                            CubicKeyframe(24, duration: 0.62)
                        }
                    }
                    // The first step finds the view already there; the trigger starts it then.
                    .id("\(item)")
            }
        }
        .position(layout.heroCenter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
