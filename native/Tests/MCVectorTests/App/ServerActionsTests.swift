// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// Clone, delete and save-as-template against the real core. Every server
/// these tests make is a clone of the second fixture server, deleted again.
@Suite("ServerActions", .serialized)
@MainActor
struct ServerActionsTests {
    private func loadedApp() async throws -> (AppState, FeedbackCenter, ServerActions) {
        _ = try TestCore.dataDirectory()
        let app = AppState()
        await app.reloadServers()
        let feedback = FeedbackCenter()
        return (app, feedback, ServerActions(app: app, feedback: feedback))
    }

    private func source(_ app: AppState) throws -> ServerProfile {
        try #require(app.servers.first { $0.id == TestCore.secondServerID })
    }

    @Test func cloneAsksThenAddsAndSelectsTheCopy() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        // Other suites add servers to the same core meanwhile, so compare ids, not counts.
        let before = Set(app.servers.map(\.id))
        async let done: Void = actions.clone(original)
        #expect(await FeedbackDriver.confirm(feedback) == L10n.t("common.confirm"))
        await done
        let copy = try #require(app.selectedServer)
        #expect(!before.contains(copy.id))
        #expect(app.servers.contains { $0.id == copy.id })
        #expect(copy.software == original.software)
        #expect(feedback.toast?.kind == .success)
        #expect(FileManager.default.fileExists(atPath: copy.path))

        async let deleted: Void = actions.delete(copy)
        await FeedbackDriver.confirm(feedback)
        await deleted
    }

    @Test func cloneCancelledChangesNothing() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        let selected = app.selectedServer?.id
        async let done: Void = actions.clone(original)
        await FeedbackDriver.confirm(feedback, accept: false)
        await done
        await app.reloadServers()
        // Counts move as other suites add servers to the same core; a clone
        // would have selected its copy and toasted.
        #expect(app.selectedServer?.id == selected)
        #expect(feedback.toast == nil)
    }

    @Test func deleteRemovesTheServerAndItsFolderAndSelectsAnother() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        async let cloned: Void = actions.clone(original)
        await FeedbackDriver.confirm(feedback)
        await cloned
        let copy = try #require(app.selectedServer)

        async let deleted: Void = actions.delete(copy)
        let title = await FeedbackDriver.confirm(feedback)
        await deleted
        #expect(title == L10n.t("common.delete"))
        #expect(!app.servers.contains { $0.id == copy.id })
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(app.selectedServerID == app.servers.first?.id)
        #expect(feedback.toast?.kind == .success)
    }

    @Test func deleteCancelledKeepsTheServer() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        async let done: Void = actions.delete(original)
        await FeedbackDriver.confirm(feedback, accept: false)
        await done
        await app.reloadServers()
        #expect(app.servers.contains { $0.id == original.id })
    }

    @Test func deletingAnUnknownServerSaysItFailed() async throws {
        let (_, feedback, actions) = try await loadedApp()
        async let done: Void = actions.delete(Fixtures.server("not-registered-\(UUID().uuidString)"))
        await FeedbackDriver.confirm(feedback)
        await done
        #expect(feedback.toast?.kind == .error)
    }

    @Test func saveAsTemplateAsksForANameWithADefault() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        async let done: Void = actions.saveAsTemplate(original)
        let request = await FeedbackDriver.prompt(feedback, with: "Template \(UUID().uuidString.prefix(6))")
        await done
        #expect(request?.defaultValue == L10n.t("server.create.templateDefaultName", ["name": original.name]))
        #expect(feedback.toast?.kind == .success)
    }

    @Test func saveAsTemplateCancelledSavesNothing() async throws {
        let (app, feedback, actions) = try await loadedApp()
        let original = try source(app)
        async let done: Void = actions.saveAsTemplate(original)
        await FeedbackDriver.prompt(feedback, cancel: true)
        await done
        #expect(feedback.toast == nil)
    }
}
