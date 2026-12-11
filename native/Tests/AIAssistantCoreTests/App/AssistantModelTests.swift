// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Tests for restored threads and a host-supplied thread store. Not the original Droppy Code.
import Foundation
import Synchronization
import Testing

@testable import AIAssistantCore

private final class RecordingPersistence: ThreadPersistence {
    struct Record {
        var loaded: [UUID] = []
        var documents: [ThreadDocument] = []
        var threads: [ChatThread] = []
    }

    let record = Mutex(Record())
    let stored: ThreadDocument?

    init(stored: ThreadDocument? = nil) { self.stored = stored }

    func loadDocument(threadID: UUID) async -> ThreadDocument? {
        record.withLock { $0.loaded.append(threadID) }
        return stored
    }

    func saveDocument(_ document: ThreadDocument) async { record.withLock { $0.documents.append(document) } }
    func saveThread(_ thread: ChatThread) async { record.withLock { $0.threads.append(thread) } }
}

@MainActor struct AssistantModelTests {
    private func makeModel(threads: [ChatThread]? = nil, persistence: RecordingPersistence) throws -> (
        AssistantModel, UserDefaults, String
    ) {
        let suite = "assistant-model-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let model = AssistantModel(
            settings: AssistantSettings(defaults: defaults), persistenceEnabled: true,
            threads: threads, threadPersistence: persistence
        )
        return (model, defaults, suite)
    }

    @Test func aRestoredThreadSeedsTheModelWithoutReadingTheDefaultLibrary() throws {
        let thread = ChatThread(provider: .codex, model: "m", effort: "low", runtimeMode: .supervised)
        let persistence = RecordingPersistence()
        let (model, defaults, suite) = try makeModel(threads: [thread], persistence: persistence)
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(model.threads == [thread])
        #expect(model.thread(thread.id)?.provider == .codex)
    }

    @Test func threadChangesGoToTheHostStoreInOrder() async throws {
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        let persistence = RecordingPersistence()
        let (model, defaults, suite) = try makeModel(threads: [thread], persistence: persistence)
        defer { defaults.removePersistentDomain(forName: suite) }

        model.updateThread(thread.id) { $0.title = "One" }
        model.updateThread(thread.id) { $0.title = "Two" }
        for _ in 0..<100 where persistence.record.withLock({ $0.threads.count }) < 2 {
            try await Task.sleep(for: .milliseconds(20))
        }

        let titles = persistence.record.withLock { $0.threads.map(\.title) }
        #expect(titles == ["One", "Two"])
    }

    @Test func aRuntimeLoadsAndSavesItsHistoryThroughTheHostStore() async throws {
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        let persistence = RecordingPersistence(stored: ThreadDocument(threadID: thread.id))
        let (model, defaults, suite) = try makeModel(threads: [thread], persistence: persistence)
        defer { defaults.removePersistentDomain(forName: suite) }

        let runtime = model.runtime(for: thread.id)
        await runtime.ensureLoaded()
        #expect(persistence.record.withLock { $0.loaded } == [thread.id])
        #expect(!runtime.isLoadingHistory)

        await runtime.flushPersistence()
        await runtime.flushPersistence()
        #expect(persistence.record.withLock { $0.documents.map(\.threadID) } == [thread.id, thread.id])
    }
}
