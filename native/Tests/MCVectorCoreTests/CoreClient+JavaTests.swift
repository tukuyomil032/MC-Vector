// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

/// The Java calls that never reach the network or write a runtime: the sentinel,
/// the proxy and blank-version lookups, the cancel lookup, and refusals for an
/// unknown server. Install, release listing, delete and custom-runtime calls are
/// not made here: MCVectorTests starts the core in this same process.
@Suite("CoreClient Java")
struct CoreClientJavaTests {
    @Test func theSystemJavaSentinelIsTheValueTheCoreUses() {
        #expect(CoreClient.systemJavaSentinel == "system")
    }

    /// Proxies have no Java requirement, so the lookup answers without the network.
    @Test(arguments: ["Velocity", "BungeeCord", "Waterfall"])
    func proxiesNeedNoJavaLookup(software: String) async {
        #expect(await CoreClient.requiredJava(software: software, version: "3.4.0") == nil)
    }

    @Test func aBlankVersionNeedsNoJavaLookup() async {
        #expect(await CoreClient.requiredJava(software: "Paper", version: "   ") == nil)
    }

    @Test func cancellingAnUnknownInstallReportsFalse() async {
        #expect(await CoreClient.cancelJavaInstall(operationID: UUID().uuidString.lowercased()) == false)
    }

    @Test func aServerTheCoreDoesNotKnowHasNoJavaToResolve() async {
        await expectRefused { _ = try await CoreClient.resolveJava(serverID: "missing") }
        await expectRefused { _ = try await CoreClient.javaCompatibility(serverID: "missing") }
    }
}
