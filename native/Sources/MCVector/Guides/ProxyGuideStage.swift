// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The proxy guide's drawing at one moment: the players, the proxy, two servers and
/// what moves between them. It holds no time of its own.
struct ProxyGuideStage: View {
    let frame: ProxyGuideFrame

    private typealias Layout = ProxyGuideLayout
    static let serverNames = ["lobby", "survival"]
    static let serverPorts = ["25566", "25567"]

    var body: some View {
        ZStack {
            lines
            playersTile.position(Layout.players)
            proxyTile.position(Layout.proxy)
            jar
            files
            ForEach(0..<2, id: \.self) { index in
                serverTile(index).position(Layout.servers[index])
            }
            ForEach(0..<2, id: \.self) { secret($0) }
            refusal
            player
        }
        .frame(width: Layout.size.width, height: Layout.size.height)
        // The time moves everything; an animation around it would move it twice.
        .transaction { $0.animation = nil }
        .accessibilityHidden(true)
    }

    // MARK: Lines

    /// A shape for each line: one canvas for all is drawn in tiles, which come apart for a
    /// frame when a scene starts over.
    private var lines: some View {
        ZStack {
            line(Layout.entrance, frame.entranceLine, .accentColor)
            ForEach(0..<2, id: \.self) { line(Layout.toServer($0), frame.serverLines[$0], .accentColor) }
            line(Layout.detour, frame.detour, .red.opacity(0.8), dash: [5, 6]).opacity(frame.detourOpacity)
        }
    }

    private func line(_ curve: Layout.Curve, _ part: Double, _ color: Color, dash: [CGFloat] = []) -> some View {
        Path { path in
            path.move(to: curve.start)
            path.addCurve(to: curve.end, control1: curve.control1, control2: curve.control2)
        }
        .trim(from: 0, to: part)
        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dash))
        // A round cap would show as a dot before the line starts.
        .opacity(part > 0 ? 1 : 0)
    }

    // MARK: Tiles

    private var playersTile: some View {
        VStack(spacing: 6) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 64, height: 64)
                .modifier(StageTile(tint: .secondary, cornerRadius: 18))
            Text(L10n.t("proxySetup.players")).font(.caption).foregroundStyle(.secondary)
        }
        .offset(y: 10)
        .opacity(frame.players)
    }

    private var proxyTile: some View {
        VStack(spacing: 6) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.indigo)
            Text(verbatim: "Velocity").font(.headline)
            Text(verbatim: "localhost:25565").font(.caption.monospaced()).foregroundStyle(.secondary)
        }
        .frame(width: Layout.proxySize.width, height: Layout.proxySize.height)
        .modifier(StageTile(tint: .indigo, cornerRadius: 18))
    }

    private func serverTile(_ index: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: frame.secrets[index] >= 1 ? "lock.fill" : "server.rack")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.green)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: Self.serverNames[index]).font(.headline)
                ZStack(alignment: .leading) {
                    Text(verbatim: "Paper").opacity(1 - frame.ports[index])
                    Text(verbatim: "127.0.0.1:\(Self.serverPorts[index])").opacity(frame.ports[index])
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(width: Layout.serverSize.width, height: Layout.serverSize.height)
        .modifier(StageTile(tint: .green, cornerRadius: 16))
        .opacity(frame.servers)
    }

    // MARK: Things that move

    private var jar: some View {
        StageChip(symbol: "shippingbox.fill", text: "server.jar", tint: .orange)
            .position(x: Layout.proxy.x, y: 18 + 80 * frame.jar)
            .scaleEffect(1 - 0.3 * frame.jar, anchor: .center)
            .opacity(min(frame.jar * 6, 1) * min((1 - frame.jar) / 0.3, 1))
    }

    private var files: some View {
        ZStack {
            StageChip(symbol: "doc.text.fill", text: "velocity.toml", tint: .blue)
                .position(x: Layout.proxy.x - 74, y: Layout.proxy.y + 20 + 58 * frame.settingsFile)
                .opacity(frame.settingsFile)
            StageChip(symbol: "key.fill", text: "forwarding.secret", tint: .yellow)
                .position(x: Layout.proxy.x + 70, y: Layout.proxy.y + 20 + 58 * frame.secretFile)
                .opacity(frame.secretFile)
        }
    }

    @ViewBuilder
    private func secret(_ index: Int) -> some View {
        let part = frame.secrets[index]
        if part > 0, part < 1 {
            Image(systemName: "key.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.yellow)
                .padding(7)
                .background(.background, in: Circle())
                .position(Layout.toServer(index).point(at: part))
        }
    }

    private var refusal: some View {
        Image(systemName: "xmark.circle.fill")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white, .red)
            .scaleEffect(0.6 + 0.4 * frame.refusal)
            .opacity(frame.refusal)
            .position(Layout.detour.end)
    }

    @ViewBuilder
    private var player: some View {
        if let route = frame.player {
            Image(systemName: "person.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                .position(Layout.position(of: route))
                .opacity(frame.playerOpacity)
        }
    }
}

/// A box of the drawing: an opaque face, so that lines end at its edge.
private struct StageTile: ViewModifier {
    let tint: Color
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(tint.opacity(0.12), in: shape)
            .background(.background, in: shape)
            .overlay(shape.strokeBorder(tint.opacity(0.5), lineWidth: 1))
    }
}

/// A file name on a small tag.
private struct StageChip: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(verbatim: text)
        }
        .font(.caption.monospaced())
        .fixedSize()
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.background, in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.5)))
    }
}
