// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The Proxy Network screen as one picture (layout E): players → the proxy
/// tile, where the software and port are chosen → every backend as a tile.
/// Pressing a server tile connects it with a line and shows its new port;
/// the bar at the bottom sums up and builds.
struct ProxyView: View {
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @State private var model = ProxyModel(build: ProxyView.buildWithCore)

    private var candidates: [ServerProfile] { ProxyModel.candidates(app.servers) }
    private var changes: [ProxyModel.PlannedChange] { model.plannedChanges(in: candidates) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView {
                    diagram
                        .padding(.horizontal, 28)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }
            Divider()
            bottomBar
        }
        .animation(Motion.snappy, value: changes)
        .animation(Motion.snappy, value: model.software)
        .animation(Motion.standard, value: candidates.map(\.id))
        #if DEBUG
            .task { await runCapturePreset() }
        #endif
    }

    #if DEBUG
        /// What a capture or E2E state does once the screen shows.
        enum CapturePreset { case selectAll, confirmBuild, build }
        static var capturePreset: CapturePreset?

        private func runCapturePreset() async {
            guard let preset = Self.capturePreset else { return }
            Self.capturePreset = nil
            model.toggleAll(in: candidates)
            guard preset != .selectAll else { return }
            try? await Task.sleep(for: .milliseconds(300))
            await build()
            if preset == .build { CaptureState.proxyBuildFinished = true }
        }
    #endif

    // MARK: Diagram

    private var diagram: some View {
        HStack(alignment: .center, spacing: 0) {
            playersNode
            Rectangle().fill(Color.accentColor.opacity(0.7)).frame(width: 44, height: 1.5)
            ProxyTile(model: model)
            ProxyConnectors(rows: candidates.count, connected: connectedRows)
            serverColumn
        }
    }

    /// Indexes of the connected servers in the column.
    private var connectedRows: [Int] {
        candidates.enumerated().filter { model.isSelected($0.element.id) }.map(\.offset)
    }

    private var playersNode: some View {
        VStack(spacing: 6) {
            Image(systemName: "person.3.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 48)
                .glassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(L10n.t("proxySetup.players")).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var serverColumn: some View {
        if candidates.isEmpty {
            Text(L10n.t("proxySetup.noBackendServers"))
                .foregroundStyle(.secondary)
                .frame(width: ProxyConnectors.columnWidth, height: ProxyConnectors.tileHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.tertiary))
        } else {
            VStack(spacing: ProxyConnectors.tileGap) {
                ForEach(candidates, id: \.id) { server in
                    ServerTile(
                        server: server, change: changes.first { $0.serverID == server.id },
                        toggle: { model.toggle(server.id) }
                    )
                    .disabled(model.isBuilding)
                    .transition(.motionFade)
                }
            }
            .frame(width: ProxyConnectors.columnWidth)
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Text(
                L10n.t(
                    "proxySetup.summary",
                    [
                        "software": model.software.rawValue, "port": model.port.map { String($0) } ?? "—",
                        "count": changes.count,
                    ])
            )
            .font(.callout.weight(.medium))
            .contentTransition(.numericText(value: Double(changes.count)))
            if changes.isEmpty && !candidates.isEmpty {
                Text(L10n.t("proxySetup.pickHint"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .transition(.motionFade)
            }
            Spacer()
            Button(L10n.t("proxySetup.viewHelp")) { app.navigate(to: .proxyHelp) }
                .glassButtonStyle()
                .controlSize(.large)
            Button {
                Task { await build() }
            } label: {
                ZStack {
                    // The label keeps the button's width while the spinner shows.
                    Text(L10n.t("proxySetup.buildNetwork")).opacity(model.isBuilding ? 0 : 1)
                    if model.isBuilding { ProgressView().controlSize(.small).transition(.motionFade) }
                }
            }
            .glassButtonStyle(prominent: true)
            .controlSize(.large)
            .disabled(!model.canBuild)
            .accessibilityLabel(L10n.t(model.isBuilding ? "proxySetup.building" : "proxySetup.buildNetwork"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func build() async {
        if await model.buildNetwork(candidates: candidates, feedback: feedback) {
            await app.reloadServers(selectFirstIfMissing: false)
        }
    }

    /// "Paper 1.21.10 (Port: 25565)".
    static func detail(_ server: ServerProfile) -> String {
        L10n.t(
            "proxySetup.backendDetail",
            ["software": server.software, "version": server.version, "port": server.port.map(String.init) ?? "-"])
    }

    /// Rewrites the backends through the core; the count of servers changed.
    private static func buildWithCore(software: ProxySoftware, port: Int, ids: [String]) async throws(CoreError)
        -> Int
    {
        try await CoreClient.configureProxyNetwork(software: software.rawValue, port: port, backendServerIDs: ids)
            .count
    }
}

// MARK: Pieces

/// The proxy as a tile: its three programs as small tiles, the port under
/// them, and a line about the chosen program.
private struct ProxyTile: View {
    @Bindable var model: ProxyModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(.indigo)
                Text(L10n.t("proxySetup.dialogTitle")).font(.callout.weight(.semibold))
            }
            HStack(spacing: 6) {
                ForEach(ProxySoftware.allCases) { software in
                    chip(software)
                }
            }
            HStack(spacing: 8) {
                Text(L10n.t("proxySetup.proxyPort")).font(.caption).foregroundStyle(.secondary)
                RollingNumberField(
                    title: L10n.t("proxySetup.proxyPort"), text: $model.portText, range: ProxyModel.portRange
                )
                .fixedSize()
                .infoHint(L10n.t("proxySetup.portHint"))
            }
            Text(L10n.t(model.software.noteKey))
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(model.isBuilding)
        .padding(14)
        .frame(width: 280, alignment: .leading)
        .glassSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func chip(_ software: ProxySoftware) -> some View {
        let isOn = model.software == software
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            model.software = software
        } label: {
            VStack(spacing: 4) {
                Image(systemName: software.symbol).font(.system(size: 14, weight: .semibold))
                Text(software.rawValue).font(.caption2.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(isOn ? Color.accentColor : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(isOn ? 0.14 : 0), in: shape)
            .overlay(
                shape.strokeBorder(isOn ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isOn ? 1.5 : 1)
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t(software.labelKey))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Curves from the proxy tile to the connected server tiles.
struct ProxyConnectors: View {
    let rows: Int
    let connected: [Int]

    static let tileHeight: CGFloat = 64
    static let tileGap: CGFloat = 10
    static let columnWidth: CGFloat = 260

    /// The vertical centre of each connected tile, for a column of `rows`
    /// tiles centred on `height` (where the proxy tile's middle is).
    nonisolated static func targetYs(rows: Int, connected: [Int], height: CGFloat) -> [CGFloat] {
        let pitch = tileHeight + tileGap
        let columnHeight = CGFloat(rows) * pitch - tileGap
        let top = height / 2 - columnHeight / 2
        return connected.filter { $0 >= 0 && $0 < rows }.map { top + CGFloat($0) * pitch + tileHeight / 2 }
    }

    var body: some View {
        Canvas { context, size in
            let mid = size.height / 2
            for target in Self.targetYs(rows: rows, connected: connected, height: size.height) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: mid))
                path.addCurve(
                    to: CGPoint(x: size.width, y: target), control1: CGPoint(x: size.width * 0.55, y: mid),
                    control2: CGPoint(x: size.width * 0.45, y: target))
                context.stroke(path, with: .color(.accentColor.opacity(0.75)), lineWidth: 1.5)
            }
        }
        .frame(width: 90, height: max(CGFloat(rows) * (Self.tileHeight + Self.tileGap), 80))
        .accessibilityHidden(true)
    }
}

/// One server: connected (solid, with its port change) or not (dashed, faded).
private struct ServerTile: View {
    let server: ServerProfile
    let change: ProxyModel.PlannedChange?
    let toggle: () -> Void

    var body: some View {
        let isOn = change != nil
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isOn ? Color.accentColor : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(ServerStatusStyle.color(server.status)).frame(width: 7, height: 7)
                        Text(server.name).font(.callout.weight(.semibold)).lineLimit(1)
                    }
                    if let change {
                        PortChangeText(change: change).transition(.motionFade)
                    } else {
                        Text("\(server.software) \(server.version)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .transition(.motionFade)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: ProxyConnectors.tileHeight)
            .background(Color.accentColor.opacity(isOn ? 0.1 : 0), in: shape)
            .overlay {
                if isOn {
                    shape.strokeBorder(Color.accentColor, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.tertiary)
                }
            }
            .opacity(isOn ? 1 : 0.7)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(L10n.t(isOn ? "proxySetup.disconnect" : "proxySetup.connect"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(ProxyView.detail(server))
    }
}

/// "25565 → 25566", the new port in the accent color (red when none is free).
private struct PortChangeText: View {
    let change: ProxyModel.PlannedChange

    var body: some View {
        HStack(spacing: 5) {
            Text(change.currentPort.map { String($0) } ?? "—").foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
            Text(change.newPort.map { String($0) } ?? L10n.t("proxySetup.portUnavailable"))
                .foregroundStyle(change.newPort == nil ? Color.red : Color.accentColor)
        }
        .font(.caption.monospacedDigit())
    }
}
