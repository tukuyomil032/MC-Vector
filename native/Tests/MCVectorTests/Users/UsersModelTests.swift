// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// UsersModel against the real core. Each test clones the second fixture
/// server and edits its four list files, then deletes the clone again.
///
/// Not covered: adding a player by name. The core asks Mojang for the player's
/// UUID before it writes, so those calls would reach the network. Names that
/// are refused (invalid) are still checked, because they fail before any lookup.
/// A live command that succeeds needs a running server, so only the failing
/// command path (server not running) is tested. Serialized: the lists are
/// files in the shared core.
@Suite("UsersModel", .serialized)
@MainActor
struct UsersModelTests {
    /// Runs `body` on a fresh clone of the second fixture server, then deletes it.
    private func withServer<T>(_ body: (ServerProfile) async throws -> T) async throws -> T {
        _ = try TestCore.dataDirectory()
        let server = try await CoreClient.cloneServer(
            id: TestCore.secondServerID, name: "users-\(UUID().uuidString.prefix(8))")
        do {
            let result = try await body(server)
            _ = try? await CoreClient.deleteServer(id: server.id)
            return result
        } catch {
            _ = try? await CoreClient.deleteServer(id: server.id)
            throw error
        }
    }

    private func write(_ text: String, _ file: String, in server: ServerProfile) throws {
        try TestDirectory.write(text, to: file, in: URL(fileURLWithPath: server.path))
    }

    /// The text a refused name or address shows, as the model passes it on.
    private func refusedText(_ code: String) -> String {
        CoreError(code: code, message: "", retryable: false).uiText
    }

    private func loadedModel(_ server: ServerProfile) async -> UsersModel {
        let model = UsersModel(serverID: server.id)
        await model.reload()
        return model
    }

    private let steveBans = """
        [{"name":"Griefer","created":"2026-01-01 00:00:00 +0000","source":"Console","expires":"forever","reason":"Banned by Admin"}]
        """

    // MARK: Loading

    @Test func aNewModelIsLoadingAndEmpty() {
        let model = UsersModel(serverID: "not-loaded")
        #expect(model.load == .loading)
        #expect(!model.hasLoaded)
        #expect(model.pendingAdds.isEmpty)
        #expect(model.pendingRemoves.isEmpty)
        for list in [PlayerListKind.whitelist, .ops, .bannedPlayers, .bannedIps] {
            #expect(model.entries(list).isEmpty)
        }
    }

    @Test func aServerWithEmptyListsLoadsEmpty() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            #expect(model.load == .loaded)
            #expect(model.hasLoaded)
            #expect(model.entries(.whitelist).isEmpty)
            #expect(model.entries(.ops).isEmpty)
            #expect(model.entries(.bannedPlayers).isEmpty)
            #expect(model.entries(.bannedIps).isEmpty)
        }
    }

    @Test func eachListReadsItsOwnFile() async throws {
        try await withServer { server in
            try write(#"[{"uuid":"1111","name":"Alex"}]"#, "whitelist.json", in: server)
            try write(#"[{"name":"Admin","level":4,"bypassesPlayerLimit":false}]"#, "ops.json", in: server)
            try write(steveBans, "banned-players.json", in: server)
            try write(
                #"[{"ip":"10.0.0.5","name":"unknown","reason":"IP Banned","source":"Console"}]"#,
                "banned-ips.json", in: server)

            let model = await loadedModel(server)

            #expect(model.entries(.whitelist).map(\.name) == ["Alex"])
            #expect(model.entries(.ops).map(\.name) == ["Admin"])
            #expect(model.entries(.ops).first?.level == 4)
            #expect(model.entries(.bannedPlayers).map(\.name) == ["Griefer"])
            #expect(model.entries(.bannedPlayers).first?.reason == "Banned by Admin")
            #expect(model.entries(.bannedIps).map(\.ip) == ["10.0.0.5"])
        }
    }

    @Test func aMissingListFileIsAnEmptyList() async throws {
        try await withServer { server in
            try FileManager.default.removeItem(
                at: URL(fileURLWithPath: server.path).appendingPathComponent("whitelist.json"))
            let model = await loadedModel(server)
            #expect(model.load == .loaded)
            #expect(model.entries(.whitelist).isEmpty)
        }
    }

    @Test func aMalformedListFailsTheLoad() async throws {
        try await withServer { server in
            try write("{not json", "whitelist.json", in: server)
            let model = await loadedModel(server)
            guard case .failed(let error) = model.load else {
                Issue.record("expected a failed load, got \(model.load)")
                return
            }
            #expect(error.code == "player.malformed_list")
            #expect(!model.hasLoaded)
        }
    }

    @Test func aListOverTheSizeLimitFailsTheLoad() async throws {
        try await withServer { server in
            let oversized = String(repeating: " ", count: 4 * 1024 * 1024 + 1)
            try write(oversized, "ops.json", in: server)
            let model = await loadedModel(server)
            guard case .failed(let error) = model.load else {
                Issue.record("expected a failed load, got \(model.load)")
                return
            }
            #expect(error.code == "player.list_too_large")
        }
    }

    @Test func aLaterFailureKeepsTheListsOnScreen() async throws {
        try await withServer { server in
            try write(#"[{"uuid":"1111","name":"Alex"}]"#, "whitelist.json", in: server)
            let model = await loadedModel(server)
            #expect(model.entries(.whitelist).map(\.name) == ["Alex"])

            try write("{not json", "whitelist.json", in: server)
            await model.reload()

            guard case .failed = model.load else {
                Issue.record("expected a failed reload, got \(model.load)")
                return
            }
            #expect(model.hasLoaded)
            #expect(model.lists.whitelist.map(\.name) == ["Alex"])
        }
    }

    // MARK: Adding

    @Test func addingAnAddressBansIt() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            let outcome = await model.add("192.168.1.10", to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(outcome == .done)
            #expect(model.entries(.bannedIps).map(\.ip) == ["192.168.1.10"])
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("users.toast.listUpdated"))
            #expect(model.pendingAdds.isEmpty)
        }
    }

    @Test func anAddressIsSavedInItsCanonicalForm() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            let outcome = await model.add("  2001:DB8::1  ", to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(outcome == .done)
            #expect(model.entries(.bannedIps).map(\.ip) == ["2001:db8::1"])
        }
    }

    @Test func anAddressAlreadyBannedIsReportedAndNotAddedTwice() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)
            _ = await model.add("10.0.0.8", to: .bannedIps, runtime: runtime, feedback: feedback)

            let again = await model.add("10.0.0.8", to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(again == .done)
            #expect(model.entries(.bannedIps).count == 1)
            #expect(feedback.toast?.kind == .info)
            #expect(feedback.toast?.title == L10n.t("users.toast.alreadyExists"))
        }
    }

    @Test func anEmptyValueAsksForTheFieldAndSavesNothing() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            let player = await model.add("   ", to: .whitelist, runtime: runtime, feedback: feedback)
            let address = await model.add("", to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(player == .invalid(L10n.t("users.validation.playerRequired")))
            #expect(address == .invalid(L10n.t("users.validation.ipRequired")))
            #expect(model.entries(.whitelist).isEmpty)
            #expect(model.entries(.bannedIps).isEmpty)
            #expect(feedback.toast == nil)
            #expect(feedback.modal == nil)
        }
    }

    @Test(arguments: ["not-an-ip", "999.1.1.1"])
    func anInvalidAddressIsRefusedUnderTheField(address: String) async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            let outcome = await model.add(address, to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(outcome == .invalid(refusedText("player.invalid_ip")))
            #expect(model.entries(.bannedIps).isEmpty)
            #expect(feedback.toast == nil)
            #expect(feedback.modal == nil)
        }
    }

    @Test(arguments: ["../stop", "bad name", "this_name_is_longer_than_16"])
    func anInvalidPlayerNameIsRefusedBeforeAnyLookup(name: String) async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            let outcome = await model.add(name, to: .ops, runtime: runtime, feedback: feedback)

            #expect(outcome == .invalid(refusedText("player.invalid_name")))
            #expect(model.entries(.ops).isEmpty)
            #expect(feedback.modal == nil)
        }
    }

    @Test func aSaveInProgressShowsItsSpinnerUntilItFinishes() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)
            model.capturePendingAddDelay = .milliseconds(400)

            async let outcome = model.add("10.0.0.7", to: .bannedIps, runtime: runtime, feedback: feedback)
            for _ in 0..<300 where !model.pendingAdds.contains(.bannedIps) {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(model.pendingAdds.contains(.bannedIps))

            #expect(await outcome == .done)
            #expect(model.pendingAdds.isEmpty)
        }
    }

    // MARK: Removing

    @Test func removingAnEntryDropsItFromTheList() async throws {
        try await withServer { server in
            try write(#"[{"uuid":"1111","name":"Alex"}]"#, "whitelist.json", in: server)
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            await model.remove("alex", from: .whitelist, runtime: runtime, feedback: feedback)

            #expect(model.entries(.whitelist).isEmpty)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("users.toast.removed"))
            #expect(model.pendingRemoves.isEmpty)
        }
    }

    @Test func removingAnEntryThatIsNotThereIsNotAnError() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            await model.remove("10.9.9.9", from: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(model.entries(.bannedIps).isEmpty)
            #expect(feedback.toast?.title == L10n.t("users.toast.removed"))
            #expect(feedback.modal == nil)
        }
    }

    @Test func removingAnInvalidAddressShowsAnError() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)

            await model.remove("not-an-ip", from: .bannedIps, runtime: runtime, feedback: feedback)

            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("users.toast.removeFailed"))
            #expect(model.pendingRemoves.isEmpty)
        }
    }

    @Test func removingFromAServerThatIsNotRegisteredShowsAnError() async throws {
        _ = try TestCore.dataDirectory()
        let model = UsersModel(serverID: "no-such-server-\(UUID().uuidString)")
        let feedback = FeedbackCenter()
        let runtime = ServerRuntime(feedback: feedback)

        await model.remove("10.0.0.1", from: .bannedIps, runtime: runtime, feedback: feedback)

        let request = await FeedbackDriver.error(feedback)
        #expect(request?.title == L10n.t("users.toast.removeFailed"))
    }

    // MARK: Running server

    @Test func aRunningServerGetsTheCommandAndAWarningWhenItFails() async throws {
        try await withServer { server in
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)
            // The status says online, but no process runs, so the command fails.
            runtime.setForCapture(serverID: server.id, status: "online", lines: [], memory: nil)

            let outcome = await model.add("10.0.0.9", to: .bannedIps, runtime: runtime, feedback: feedback)

            #expect(outcome == .done)
            #expect(model.entries(.bannedIps).map(\.ip) == ["10.0.0.9"])
            #expect(feedback.toast?.kind == .warning)
            #expect(feedback.toast?.title == L10n.t("users.toast.liveCommandFailed"))
        }
    }

    @Test func aRunningServerRemovalStillDropsTheEntryAndWarns() async throws {
        try await withServer { server in
            try write(
                steveBans.replacingOccurrences(of: "Griefer", with: "Griefer2"), "banned-players.json", in: server)
            let model = await loadedModel(server)
            let feedback = FeedbackCenter()
            let runtime = ServerRuntime(feedback: feedback)
            runtime.setForCapture(serverID: server.id, status: "online", lines: [], memory: nil)

            await model.remove("Griefer2", from: .bannedPlayers, runtime: runtime, feedback: feedback)

            #expect(model.entries(.bannedPlayers).isEmpty)
            #expect(feedback.toast?.kind == .warning)
            #expect(feedback.toast?.title == L10n.t("users.toast.liveCommandFailed"))
        }
    }

    @Test func everyMessageHasJapaneseText() {
        for key in [
            "users.validation.playerRequired", "users.validation.ipRequired", "users.toast.alreadyExists",
            "users.toast.listUpdated", "users.toast.removed", "users.toast.addFailed", "users.toast.removeFailed",
            "users.toast.liveCommandFailed",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}

@Suite("UsersModel rows")
struct UsersModelRowTests {
    private func player(
        _ name: String, uuid: String? = nil, level: UInt8? = nil, created: String? = nil, ip: String? = nil
    ) -> PlayerEntry {
        PlayerEntry(
            uuid: uuid, name: name, level: level, created: created, source: nil, expires: nil, reason: nil, ip: ip,
            bypassesPlayerLimit: nil)
    }

    @Test func aRowStaysTheSameWhenTheServerWritesItAgain() {
        let saved = UsersModel.rows([player("Alex", level: 4)])
        let written = UsersModel.rows([player("Alex", uuid: "u", level: 3, created: "2026-12-31 10:00:00 +0900")])
        #expect(saved.map(\.id) == written.map(\.id))
    }

    @Test func addressesAreToldApartAndNotByTheirName() {
        let rows = UsersModel.rows([player("unknown", ip: "10.0.0.1"), player("unknown", ip: "10.0.0.2")])
        #expect(rows.map(\.id) == ["10.0.0.1", "10.0.0.2"])
    }

    @Test func aNameThatIsThereTwiceHasTwoRows() {
        let rows = UsersModel.rows([player("Alex", uuid: "a"), player("alex", uuid: "b")])
        #expect(Set(rows.map(\.id)).count == 2)
        #expect(rows.map(\.entry.uuid) == ["a", "b"])
    }
}
