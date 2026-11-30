// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

/// The server jar calls that never reach the provider: the cancel lookup, the
/// identity of an upgrade operation, and refusals for an unknown plan or server.
/// Version lists and availability reach the provider and are not called here.
@Suite("CoreClient server jar")
struct CoreClientServerJarTests {
    @Test func cancellingAnUnknownUpgradeReportsFalse() async {
        #expect(await CoreClient.cancelServerJarUpgrade(operationID: UUID().uuidString.lowercased()) == false)
    }

    @Test func anUpgradeWithAnUnknownPlanIsIdentifiedAndRefused() async {
        let operation = CoreClient.executeServerJarUpgrade(planID: "plan-never-issued")
        #expect(UUID(uuidString: operation.operationID) != nil)
        #expect(operation.operationID == operation.operationID.lowercased())
        for await _ in operation.progress {}
        await expectRefused { _ = try await operation.value() }
    }

    @Test func aPlanForAnUnknownServerIsRefused() async {
        await expectRefused { _ = try await CoreClient.prepareServerJarUpgrade(serverID: "missing") }
    }
}
