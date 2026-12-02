// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The proxy software the network can be built for (React ProxySetupView).
enum ProxySoftware: String, CaseIterable, Identifiable, Sendable {
    case velocity = "Velocity"
    case waterfall = "Waterfall"
    case bungeeCord = "BungeeCord"

    var id: String { rawValue }

    var labelKey: String {
        switch self {
        case .velocity: "proxySetup.velocityRecommended"
        case .waterfall: "proxySetup.waterfall"
        case .bungeeCord: "proxySetup.bungeecord"
        }
    }

    /// One line on what the program is good for.
    var noteKey: String {
        switch self {
        case .velocity: "proxySetup.note.velocity"
        case .waterfall: "proxySetup.note.waterfall"
        case .bungeeCord: "proxySetup.note.bungeecord"
        }
    }

    var symbol: String {
        switch self {
        case .velocity: "bolt.fill"
        case .waterfall: "drop.fill"
        case .bungeeCord: "link"
        }
    }

    /// True for a server that is itself a proxy and so cannot be a backend.
    static func isProxy(software: String) -> Bool {
        allCases.contains { $0.rawValue == software }
    }
}

/// The Proxy Network screen's state: the chosen software and port, the
/// selected backends, and the build in progress.
@MainActor @Observable
final class ProxyModel {
    /// Builds the network; returns how many backends were rewritten.
    typealias Build = @MainActor (ProxySoftware, Int, [String]) async throws(CoreError) -> Int

    static let defaultPort = 25577
    static let portRange = 1...65535

    var software: ProxySoftware = .velocity
    /// The port field's text (RollingNumberField edits text).
    var portText = String(ProxyModel.defaultPort)
    private(set) var selected: Set<String> = []
    private(set) var isBuilding = false

    private let build: Build

    init(build: @escaping Build) {
        self.build = build
    }

    var port: Int? {
        guard let value = Int(portText), Self.portRange.contains(value) else { return nil }
        return value
    }

    // MARK: Backends

    /// Servers that can be backends: not a proxy, and not named like one
    /// (React keeps "proxy" names out too).
    nonisolated static func candidates(_ servers: [ServerProfile]) -> [ServerProfile] {
        servers.filter { !ProxySoftware.isProxy(software: $0.software) && !$0.name.lowercased().contains("proxy") }
    }

    /// The selected IDs still listed, in list order; a server deleted or
    /// renamed into a proxy since it was ticked is never sent.
    func selectedIDs(in candidates: [ServerProfile]) -> [String] {
        candidates.map(\.id).filter(selected.contains)
    }

    func isSelected(_ id: String) -> Bool { selected.contains(id) }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    /// The Select all box: on, off, or mixed.
    enum AllState: Equatable { case none, some, all }

    func allState(in candidates: [ServerProfile]) -> AllState {
        let count = selectedIDs(in: candidates).count
        if count == 0 { return .none }
        return count == candidates.count ? .all : .some
    }

    /// Select all clears a full selection and fills any other one.
    func toggleAll(in candidates: [ServerProfile]) {
        if allState(in: candidates) == .all {
            selected.subtract(candidates.map(\.id))
        } else {
            selected.formUnion(candidates.map(\.id))
        }
    }

    // MARK: Preview

    /// The core's first backend port (mcvector_core::proxy_network::BACKEND_PORT_START).
    nonisolated static let backendPortStart = 25566

    /// The ports Build Network gives the backends, in order: 25566 upward,
    /// skipping the proxy's own port, as the core does. nil past 65535 (the
    /// core refuses the whole build then).
    nonisolated static func plannedPorts(count: Int, proxyPort: Int?) -> [Int?] {
        var ports: [Int?] = []
        var next = backendPortStart
        for _ in 0..<max(0, count) {
            if next == proxyPort { next += 1 }
            ports.append(next <= 65535 ? next : nil)
            next += 1
        }
        return ports
    }

    /// One backend's change: its port now and after the build.
    struct PlannedChange: Equatable, Identifiable {
        let serverID: String
        let name: String
        let currentPort: Int?
        let newPort: Int?

        var id: String { serverID }
    }

    /// What Build Network will write, for the selected backends in order.
    func plannedChanges(in candidates: [ServerProfile]) -> [PlannedChange] {
        let picked = candidates.filter { selected.contains($0.id) }
        let ports = Self.plannedPorts(count: picked.count, proxyPort: port)
        return zip(picked, ports).map { server, newPort in
            PlannedChange(
                serverID: server.id, name: server.name, currentPort: server.port.map(Int.init), newPort: newPort)
        }
    }

    // MARK: Building

    /// Build is offered while a valid port is typed and nothing is running;
    /// like React, zero backends is allowed (the confirm warns about it).
    var canBuild: Bool { port != nil && !isBuilding }

    /// The confirm's text: fewer than two backends puts that warning first.
    static func confirmText(selectedCount: Int) -> (description: String, body: String?) {
        if selectedCount < 2 {
            return (L10n.t("proxySetup.confirmFewServers"), L10n.t("proxy.confirmRewriteProperties"))
        }
        return (L10n.t("proxy.confirmRewriteProperties"), nil)
    }

    /// Asks, builds, then reports with a toast. Returns true when built.
    @discardableResult
    func buildNetwork(candidates: [ServerProfile], feedback: FeedbackCenter) async -> Bool {
        guard canBuild, let port else { return false }
        let ids = selectedIDs(in: candidates)
        let text = Self.confirmText(selectedCount: ids.count)
        let description = [text.description, text.body].compactMap(\.self).joined(separator: "\n\n")
        guard
            await feedback.confirm(
                title: L10n.t("proxySetup.dialogTitle"), description: description,
                confirmLabel: L10n.t("proxySetup.buildNetwork"))
        else { return false }
        withAnimation(Motion.snappy) { isBuilding = true }
        defer { withAnimation(Motion.snappy) { isBuilding = false } }
        do {
            let count = try await build(software, port, ids)
            feedback.toast(
                .success,
                L10n.t(
                    "proxy.settingsUpdated",
                    ["count": count, "software": software.rawValue, "port": port]))
            return true
        } catch {
            feedback.showError(L10n.t("proxy.configError"), message: error.uiText)
            return false
        }
    }
}
