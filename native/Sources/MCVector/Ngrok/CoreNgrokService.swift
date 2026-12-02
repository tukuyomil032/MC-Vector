// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// NgrokModel's service backed by the core, plus the conversions from the
/// core's records to the screens' values.
@MainActor
final class CoreNgrokService: NgrokService {
    func tokenState() async throws(CoreError) -> NgrokTokenState {
        Self.tokenState(try await CoreClient.ngrokTokenStatus())
    }

    func setToken(_ token: String) async throws(CoreError) {
        try await CoreClient.setNgrokToken(token)
    }

    func snapshot() async throws(CoreError) -> NgrokSnapshotValue {
        Self.snapshot(await CoreClient.ngrokSnapshot())
    }

    func start(port: Int, serverID: String) async throws(CoreError) {
        try await CoreClient.startNgrok(port: port, serverID: serverID)
    }

    func stop() async throws(CoreError) {
        try await CoreClient.stopNgrok()
    }

    // MARK: Conversions

    nonisolated static func tokenState(_ status: NgrokTokenStatus) -> NgrokTokenState {
        switch status {
        case .missing: .missing
        case .present: .present
        case .accessDenied: .accessDenied
        }
    }

    /// The core reports progress as 0...100 and the URL beside the status.
    nonisolated static func state(_ status: NgrokStatus, url: String?) -> NgrokState {
        switch status {
        case .stopped: .stopped
        case .downloading(let progress): .downloading(min(Double(progress), 100) / 100)
        case .connecting: .connecting
        // A connected event without a URL is still connecting for the screen.
        case .connected: url.map { .connected(url: $0) } ?? .connecting
        case .error(let message): .error(message)
        case .stopping: .stopping
        }
    }

    nonisolated static func snapshot(_ snapshot: NgrokSnapshot) -> NgrokSnapshotValue {
        NgrokSnapshotValue(
            state: state(snapshot.status, url: snapshot.url), serverID: snapshot.serverId, log: snapshot.recentLog)
    }

    /// Forwards the core's ngrok events to the model on the main actor.
    func subscribe(_ model: NgrokModel) {
        CoreClient.subscribeNgrokEvents(NgrokEventForwarder(model: model))
    }
}

/// Receives the core's events on its threads and hands them to the model.
private final class NgrokEventForwarder: NgrokEventObserver, @unchecked Sendable {
    private weak var model: NgrokModel?

    init(model: NgrokModel) {
        self.model = model
    }

    func onStatus(event: NgrokStatusEvent) {
        let state = CoreNgrokService.state(event.status, url: event.url)
        let serverID = event.serverId
        Task { @MainActor [weak model] in model?.receive(state: state, serverID: serverID) }
    }

    func onLog(event: NgrokLogEvent) {
        let line = event.line
        Task { @MainActor [weak model] in model?.receive(logLine: line) }
    }
}
