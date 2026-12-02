// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// ServerEulaSheet: when Accept and Cancel are enabled, the Accept label, and
/// the write of eula.txt through the real core. The write runs on a copy of the
/// no-EULA fixture server (ServerClone), so the fixture itself stays unaccepted.
/// Serialized.
@Suite("ServerEulaSheet", .serialized)
@MainActor
struct ServerEulaSheetTests {
    @Test func acceptNeedsTheConsentAndNothingInProgress() {
        #expect(!ServerEulaRules.canAccept(agreed: false, isSaving: false))
        #expect(ServerEulaRules.canAccept(agreed: true, isSaving: false))
        #expect(!ServerEulaRules.canAccept(agreed: true, isSaving: true))
        #expect(!ServerEulaRules.canAccept(agreed: false, isSaving: true))
    }

    @Test func theAcceptButtonSaysWhenItIsSaving() {
        #expect(ServerEulaRules.acceptKey(isSaving: false) == "server.eula.acceptAndStart")
        #expect(ServerEulaRules.acceptKey(isSaving: true) == "server.eula.saving")
    }

    @Test func cancelIsOfferedExceptWhileSaving() {
        #expect(ServerEulaRules.canCancel(isSaving: false))
        #expect(!ServerEulaRules.canCancel(isSaving: true))
    }

    @Test func acceptingWritesTheEulaThroughTheCore() async throws {
        try await ServerClone.with { clone in
            let before = try CoreClient.serverEulaStatus(id: clone.id)
            #expect(!before.accepted)

            #expect(ServerEulaRules.writeAcceptance(serverID: clone.id))

            let after = try CoreClient.serverEulaStatus(id: clone.id)
            #expect(after.accepted)
        }
    }

    @Test func aServerTheCoreDoesNotKnowCannotBeAccepted() throws {
        _ = try TestCore.dataDirectory()
        #expect(!ServerEulaRules.writeAcceptance(serverID: "no-such-server-\(UUID().uuidString.prefix(8))"))
    }

    @Test func everyKeyTheSheetUsesHasJapaneseText() {
        let keys = [
            "server.eula.title", "server.eula.openLink", "server.eula.consentLabel", "server.eula.writeError",
            "server.eula.saving", "server.eula.acceptAndStart", "common.cancel",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
