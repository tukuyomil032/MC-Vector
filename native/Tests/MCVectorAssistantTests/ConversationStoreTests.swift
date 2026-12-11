// SPDX-License-Identifier: GPL-3.0-or-later
import AIAssistantCore
import Foundation
import Testing

@testable import MCVectorAssistant

struct ConversationStoreTests {
    @Test func savesLoadsAndListsThreadDocuments() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let document = ThreadDocument(threadID: UUID())

        try await store.save(document)

        #expect(try await store.list().count == 1)
        #expect(try await store.load(threadID: document.threadID) == document)
    }

    @Test func movingAnUnboundConversationUpdatesItsLocationForFutureSaves() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let document = ThreadDocument(threadID: UUID())
        try await store.save(document)

        #expect(try await store.move(threadID: document.threadID, toServerID: "server-1"))

        try await store.save(document)
        #expect(try await store.list().isEmpty)
        #expect(try await store.list(serverID: "server-1") == [document.threadID])
        #expect(try await store.load(serverID: "server-1", threadID: document.threadID) == document)
    }

    @Test func deletingRemovesTheThreadFromItsServerDirectory() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let document = ThreadDocument(threadID: UUID())
        try await store.save(document, serverID: "server-2")

        #expect(try await store.delete(serverID: "server-2", threadID: document.threadID))
        #expect(try await !store.delete(serverID: "server-2", threadID: document.threadID))
        #expect(try await store.list(serverID: "server-2").isEmpty)
    }

    @Test func invalidServerIDsCannotEscapeTheAssistantDirectory() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)

        await #expect(throws: ConversationStoreError.invalidServerID) {
            try await store.list(serverID: "../outside")
        }
    }

    @Test func threadSettingsAreSavedListedAndMovedWithTheirHistory() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        var thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        thread.title = "Homes"
        thread.providerSessionID = "abc"
        let document = ThreadDocument(threadID: thread.id)
        try await store.saveThread(thread)
        try await store.save(document)

        #expect(try await store.listThreads().map(\.id) == [thread.id])
        #expect(try await store.list() == [thread.id])
        // Dates are stored to the second, so compare the settings that matter.
        let loaded = try await store.loadThread(threadID: thread.id)
        #expect(loaded?.title == "Homes")
        #expect(loaded?.providerSessionID == "abc")
        #expect(loaded?.provider == .claude)

        #expect(try await store.move(threadID: thread.id, toServerID: "srv"))
        #expect(try await store.listThreads().isEmpty)
        #expect(try await store.list().isEmpty)
        #expect(try await store.loadThread(serverID: "srv", threadID: thread.id)?.title == "Homes")
        #expect(try await store.loadBound(threadID: thread.id) == document)

        thread.title = "Renamed"
        try await store.saveThread(thread)
        #expect(try await store.listThreads(serverID: "srv").first?.title == "Renamed")
        #expect(try await store.listThreads().isEmpty)

        #expect(try await store.delete(serverID: "srv", threadID: thread.id))
        #expect(try await store.listThreads(serverID: "srv").isEmpty)
    }

    @Test func aThreadWithoutHistoryStillMoves() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let thread = ChatThread(provider: .codex, model: "m", effort: "low", runtimeMode: .supervised)
        try await store.saveThread(thread)
        #expect(try await store.move(threadID: thread.id, toServerID: "srv"))
        #expect(try await store.listThreads(serverID: "srv").map(\.id) == [thread.id])
    }

    @Test func aMoveNeverOverwritesAnExistingConversation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        try await store.saveThread(thread)
        try await store.saveThread(thread, serverID: "srv")
        // The unbound copy was saved first; saving to "srv" rebinds, so recreate the unbound one.
        try await store.saveThread(thread, serverID: nil)

        await #expect(throws: ConversationStoreError.destinationAlreadyExists) {
            try await store.move(threadID: thread.id, fromServerID: nil, toServerID: "srv")
        }
        #expect(try await store.listThreads().map(\.id) == [thread.id])
    }

    @Test func serverIDsCannotEscapeThroughThreadFiles() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        for bad in ["..", "a/b", "a\\b", ""] {
            await #expect(throws: ConversationStoreError.invalidServerID, "\(bad)") {
                try await store.saveThread(thread, serverID: bad)
            }
            await #expect(throws: ConversationStoreError.invalidServerID, "\(bad)") {
                try await store.move(threadID: thread.id, toServerID: bad)
            }
        }
    }

    @Test func theWorkingDirectoryIsCreatedPerLocation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let directory = try await store.workingDirectory(serverID: "srv")
        #expect(directory.lastPathComponent == "srv")
        #expect(directory.deletingLastPathComponent().lastPathComponent == "assistant")
        var isDirectory: ObjCBool = false
        #expect(
            FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        #expect(try await store.workingDirectory(serverID: nil).lastPathComponent == "unbound")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcvector-assistant-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
