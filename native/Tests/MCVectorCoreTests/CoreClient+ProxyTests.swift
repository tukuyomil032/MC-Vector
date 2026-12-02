// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorCore

/// The proxy call's refusals that need no server: ports outside 1–65535 are
/// stopped before the core, and an unknown software by the core.
@Suite("CoreClient proxy")
struct CoreClientProxyTests {
    @Test(arguments: [0, -1, 65536])
    func aPortOutsideTheRangeIsRefusedFirst(port: Int) async {
        do {
            _ = try await CoreClient.configureProxyNetwork(software: "Velocity", port: port, backendServerIDs: [])
            Issue.record("Port \(port) was accepted")
        } catch {
            #expect(error.code == "proxy.invalid_port")
        }
    }
}
