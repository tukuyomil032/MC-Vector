// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing

@testable import AIAssistantCore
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

    @Test func historyOrderRenamePinAndDeleteSurviveOpeningANewStore() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        var older = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        older.updatedAt = Date(timeIntervalSince1970: 100)
        var newer = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
        newer.updatedAt = Date(timeIntervalSince1970: 200)
        try await store.saveThread(older, serverID: "server-1")
        try await store.saveThread(newer, serverID: "server-1")
        try await store.save(ThreadDocument(threadID: newer.id), serverID: "server-1")
        try await store.rename(threadID: older.id, to: "  Spawn setup  ", serverID: "server-1")
        try await store.setPinned(true, threadID: older.id, serverID: "server-1")

        let reopened = ConversationStore(rootDirectory: root)
        let threads = try await reopened.listThreads(serverID: "server-1")
        #expect(threads.map(\.id) == [newer.id, older.id])
        let renamed = try #require(threads.last)
        #expect(renamed.title == "Spawn setup")
        #expect(renamed.hasCustomTitle)
        #expect(renamed.isPinned)
        #expect(try await reopened.threadSummaries().isEmpty)

        try await reopened.delete(serverID: "server-1", threadID: newer.id)
        try await reopened.setPinned(false, threadID: older.id, serverID: "server-1")
        let restarted = ConversationStore(rootDirectory: root)
        #expect(try await restarted.threadSummaries(serverID: "server-1").map(\.id) == [older.id])
        #expect(try await restarted.load(serverID: "server-1", threadID: newer.id) == nil)
        #expect(try await restarted.loadThread(serverID: "server-1", threadID: older.id)?.isPinned == false)
    }

    @Test func historySearchesFullMessagesAndTitlesWithinOneServer() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        var thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        thread.title = "Café survival"
        var document = ThreadDocument(threadID: thread.id)
        document.items = [
            TimelineItem(turnID: nil, content: .user(UserMessage(text: "Find the Secret Fortress."))),
            TimelineItem(
                turnID: nil,
                content: .assistant(
                    AssistantMessage(
                        text: " \n Found it. \n" + String(repeating: "x", count: 140) + " Distant Village "))),
        ]
        try await store.saveThread(thread, serverID: "server-1")
        try await store.save(document, serverID: "server-1")

        let summaries = try await store.threadSummaries(serverID: "server-1")
        let summary = try #require(summaries.first)
        #expect(summary.preview.count == 120)
        #expect(summary.preview.hasPrefix("Found it. "))
        #expect(!summary.preview.contains("\n"))
        for query in [" CAFE ", "secret fortress", "distant village"] {
            #expect(try await store.threadSummaries(serverID: "server-1", query: query) == summaries)
        }
        #expect(try await store.threadSummaries(serverID: "server-1", query: "unknown").isEmpty)
        #expect(try await store.threadSummaries(serverID: "server-2", query: "secret fortress").isEmpty)
        #expect(try await store.threadSummaries(query: "secret fortress").isEmpty)
    }

    @Test func legacyThreadJSONDefaultsMissingHistoryFields() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let id = UUID()
        let directory = try await store.workingDirectory(serverID: "server-1")
        let url = directory.appendingPathComponent(id.uuidString.lowercased() + ".thread.json")
        try Data(
            """
            {"id":"\(id.uuidString)","title":"Legacy chat","createdAt":"2026-01-01T00:00:00Z","provider":"claude"}
            """.utf8
        ).write(to: url)

        let loaded = try await store.loadThread(serverID: "server-1", threadID: id)
        let thread = try #require(loaded)
        #expect(thread.title == "Legacy chat")
        #expect(thread.provider == .claude)
        #expect(!thread.isPinned)
        #expect(!thread.hasCustomTitle)
        #expect(!thread.hasUnread)
        #expect(!thread.needsContextRebuild)
        #expect(!thread.didAttemptTitleGeneration)
        #expect(thread.lastStatus == nil)
        #expect(thread.providerSessionID == nil)
    }

    @Test func singleSummaryDoesNotRebindTheThreadAndBoundDeleteFollowsAMove() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        var thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        thread.title = "Other location"
        try await store.saveThread(thread, serverID: "other")
        thread.title = "Live"
        try await store.saveThread(thread, serverID: nil)
        let document = ThreadDocument(threadID: thread.id)
        try await store.save(document)

        #expect(try await store.threadSummary(serverID: "other", threadID: thread.id)?.title == "Other location")
        #expect(try await store.move(threadID: thread.id, toServerID: "destination"))
        #expect(try await store.threadSummary(serverID: nil, threadID: thread.id) == nil)
        #expect(try await store.threadSummary(serverID: "destination", threadID: thread.id)?.title == "Live")
        #expect(try await store.deleteBound(threadID: thread.id, fallbackServerID: nil).removed)
        #expect(try await store.threadSummary(serverID: "destination", threadID: thread.id) == nil)
        #expect(try await store.load(serverID: "destination", threadID: thread.id) == nil)
        #expect(try await store.threadSummary(serverID: "other", threadID: thread.id)?.title == "Other location")

        let reopened = ConversationStore(rootDirectory: root)
        #expect(try await reopened.deleteBound(threadID: thread.id, fallbackServerID: "other").removed)
    }

    @MainActor
    @Test func newChatStaysOffDiskUntilItsFirstSend() async throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/history-first-send-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConversationStore(rootDirectory: root)
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        try await store.bind(threadID: thread.id, serverID: "server-1")
        let suite = "assistant-first-send-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AssistantSettings(defaults: defaults)
        settings.setBinaryPath(root.appendingPathComponent("missing-claude").path, for: .claude)
        let model = AssistantModel(
            settings: settings, threads: [thread],
            threadPersistence: StoreThreadPersistence(
                store: store, binding: ServerBinding(serverID: "server-1", control: nil), onHistoryChange: nil),
            unsavedThreadIDs: [thread.id])
        let runtime = model.runtime(for: thread.id)

        model.updateThread(thread.id) { $0.effort = "low" }
        await runtime.flushPersistence()
        #expect(try await store.listThreads(serverID: "server-1").isEmpty)
        #expect(try await store.list(serverID: "server-1").isEmpty)

        runtime.draft.text = "Find the village"
        runtime.send()
        for _ in 0..<100 where runtime.sentPrompts.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        await runtime.close()
        let reopened = ConversationStore(rootDirectory: root)
        #expect(try await reopened.listThreads(serverID: "server-1").map(\.id) == [thread.id])
        let document = try #require(await reopened.load(serverID: "server-1", threadID: thread.id))
        #expect(
            document.items.contains {
                if case .user(let message) = $0.content { return message.text == "Find the village" }
                return false
            })
    }

    private func temporaryDirectory() throws -> URL {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/test-data", isDirectory: true)
            .appendingPathComponent("mcvector-assistant-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
