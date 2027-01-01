// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The tunnel's state as the screens show it (EVT-007 NgrokStatus).
enum NgrokState: Equatable, Sendable {
    case stopped
    /// The ngrok binary is being downloaded before the first start; 0...1.
    case downloading(Double)
    case connecting
    case connected(url: String)
    case error(String)
    /// A stop was asked for and has not been confirmed: never shown as stopped.
    case stopping

    /// The switch is on from the moment a start is asked for until it stops.
    var isOn: Bool {
        switch self {
        case .stopped, .error: false
        case .downloading, .connecting, .connected, .stopping: true
        }
    }

    var url: String? {
        if case .connected(let url) = self { return url }
        return nil
    }
}

/// Whether a token is stored (OP-NGROK-001); denied is not the same as missing.
enum NgrokTokenState: Equatable, Sendable {
    case missing, present, accessDenied
}

/// One tunnel snapshot (core `ngrok_snapshot`).
struct NgrokSnapshotValue: Equatable, Sendable {
    var state: NgrokState
    var serverID: String?
    var log: [String]
}

/// What NgrokModel needs from the core, so tests can stand in for it.
@MainActor
protocol NgrokService: AnyObject {
    func tokenState() async throws(CoreError) -> NgrokTokenState
    func setToken(_ token: String) async throws(CoreError)
    func snapshot() async throws(CoreError) -> NgrokSnapshotValue
    /// Downloads the binary first when it is missing, then starts.
    func start(port: Int, serverID: String) async throws(CoreError)
    func stop() async throws(CoreError)
}

/// The app's one ngrok tunnel (React ServerSettings ngrok card). The state
/// comes from the core's snapshot when a screen opens and from its events
/// after that, so leaving and coming back shows a running tunnel as on.
@MainActor @Observable
final class NgrokModel {
    static let logLimit = 200

    private(set) var state: NgrokState = .stopped
    /// The server the tunnel forwards to.
    private(set) var serverID: String?
    private(set) var log: [String] = []
    /// The token sheet is up; `startAfterSave` starts the tunnel once saved.
    var tokenSheet: TokenSheet?

    struct TokenSheet: Identifiable, Equatable {
        let id = UUID()
        let serverID: String
        let port: Int
    }

    private let service: NgrokService

    init(service: NgrokService) {
        self.service = service
    }

    /// The address to share: the tunnel URL without `tcp://`.
    nonisolated static func shareAddress(_ url: String?) -> String? {
        guard let url, !url.isEmpty else { return nil }
        return url.hasPrefix("tcp://") ? String(url.dropFirst("tcp://".count)) : url
    }

    var shareAddress: String? { Self.shareAddress(state.url) }

    /// True when the tunnel is on and forwards to `serverID`.
    func isOn(for serverID: String) -> Bool {
        state.isOn && self.serverID == serverID
    }

    // MARK: Core state

    /// Reads the core's state; called when a screen with the card opens.
    func refresh() async {
        guard let snapshot = try? await service.snapshot() else { return }
        apply(snapshot)
    }

    func apply(_ snapshot: NgrokSnapshotValue) {
        withAnimation(Motion.standard) {
            state = snapshot.state
            serverID = snapshot.serverID
            log = Array(snapshot.log.suffix(Self.logLimit))
        }
    }

    /// A status event from the core.
    func receive(state newState: NgrokState, serverID newServerID: String?) {
        withAnimation(Motion.standard) {
            state = newState
            if newServerID != nil || newState == .stopped { serverID = newServerID }
        }
    }

    /// A log line from the core (already without the token).
    func receive(logLine line: String) {
        log.append(line)
        if log.count > Self.logLimit { log.removeFirst(log.count - Self.logLimit) }
    }

    // MARK: Switch

    /// The switch: off stops; on asks for a token when none is stored, then starts.
    func setOn(_ isOn: Bool, serverID: String, port: Int?, feedback: FeedbackCenter) async {
        if !isOn {
            await stop(feedback: feedback)
            return
        }
        guard let port else {
            feedback.showError(L10n.t("native.ngrok.startFailed"), message: L10n.t("native.ngrok.noPort"))
            return
        }
        do {
            switch try await service.tokenState() {
            case .present:
                await start(port: port, serverID: serverID, feedback: feedback)
            case .missing:
                tokenSheet = TokenSheet(serverID: serverID, port: port)
            case .accessDenied:
                feedback.showError(L10n.t("native.ngrok.startFailed"), message: L10n.t("native.ngrok.keychainDenied"))
            }
        } catch {
            feedback.showError(L10n.t("native.ngrok.startFailed"), message: error.uiText)
        }
    }

    /// Change Token: the sheet without touching the stored token.
    func changeToken(serverID: String, port: Int?) {
        tokenSheet = TokenSheet(serverID: serverID, port: port ?? 25565)
    }

    /// Save and Connect. Returns the error to show inside the sheet, or nil
    /// when saved (the sheet then closes and the tunnel starts).
    func saveToken(_ token: String, feedback: FeedbackCenter) async -> String? {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sheet = tokenSheet, Self.canSave(token) else { return nil }
        do {
            try await service.setToken(token)
        } catch {
            return error.code == "ngrok.token_access_denied" ? L10n.t("native.ngrok.keychainDenied") : error.uiText
        }
        tokenSheet = nil
        log.append(L10n.t("serverSettings.ngrok.initializingWithNewToken"))
        await start(port: sheet.port, serverID: sheet.serverID, feedback: feedback)
        return nil
    }

    /// Save and Connect is offered once something is typed.
    nonisolated static func canSave(_ token: String) -> Bool {
        !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func start(port: Int, serverID: String, feedback: FeedbackCenter) async {
        withAnimation(Motion.standard) {
            state = .connecting
            self.serverID = serverID
        }
        do {
            try await service.start(port: port, serverID: serverID)
        } catch {
            // The switch goes back to whatever the core really runs now.
            withAnimation(Motion.standard) {
                state = .stopped
                self.serverID = nil
            }
            await refresh()
            feedback.showError(L10n.t("native.ngrok.startFailed"), message: error.uiText)
        }
    }

    private func stop(feedback: FeedbackCenter) async {
        withAnimation(Motion.standard) { state = .stopping }
        do {
            try await service.stop()
        } catch {
            // Not stopped for sure: keep showing it as stopping (OP-NGROK-007).
            feedback.showError(L10n.t("native.ngrok.stopFailed"), message: error.uiText)
        }
    }
}
