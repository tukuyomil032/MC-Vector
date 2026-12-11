// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorAssistant

/// The assistant's handle on one server's process: the same start, stop and restart as the
/// toolbar (EULA and Java prompts included), the console log, and the players online.
@MainActor
final class RuntimeServerControl: ServerControl {
    private let runtime: ServerRuntime
    let serverID: String

    init(runtime: ServerRuntime, serverID: String) {
        self.runtime = runtime
        self.serverID = serverID
    }

    var isRunning: Bool { Self.isRunning(runtime.status(of: serverID)) }

    /// Counted from the join and leave lines still in the console log (the runtime keeps the
    /// newest 2,000). Unknown while the server is not running.
    var onlinePlayers: Int? {
        guard isRunning else { return nil }
        return Self.players(in: (runtime.logs[serverID] ?? []).map(\.text))
    }

    func start() async throws { await runtime.start(serverID) }
    func stop() async throws { await runtime.stop(serverID) }
    func restart() async throws { await runtime.restart(serverID) }

    func recentLogLines(limit: Int) -> [String] {
        (runtime.logs[serverID] ?? []).suffix(max(0, limit)).map(\.text)
    }

    nonisolated static func isRunning(_ status: String) -> Bool {
        status == "online" || status == "starting" || status == "restarting"
    }

    /// Players online after replaying `lines` through the tracker.
    nonisolated static func players(in lines: [String]) -> Int {
        var tracker = OnlinePlayerTracker()
        for line in lines { tracker.consume(line) }
        return tracker.count
    }
}
