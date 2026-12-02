// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorCore

/// The ngrok calls that need neither the Keychain nor the network: the port
/// check before the core, and the idle snapshot.
@Suite("CoreClient ngrok")
struct CoreClientNgrokTests {
    @Test(arguments: [0, -1, 65536])
    func aPortOutsideTheRangeIsRefusedFirst(port: Int) async {
        do {
            try await CoreClient.startNgrok(port: port, serverID: "server-1")
            Issue.record("Port \(port) was accepted")
        } catch {
            #expect(error.code == "ngrok.invalid_request")
        }
    }

    @Test func anIdleTunnelReportsStoppedWithoutAnAddress() async {
        let snapshot = await CoreClient.ngrokSnapshot()
        #expect(snapshot.status == .stopped)
        #expect(snapshot.url == nil)
    }
}
