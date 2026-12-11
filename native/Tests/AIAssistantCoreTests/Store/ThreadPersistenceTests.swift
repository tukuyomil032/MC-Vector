// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Tests for the host-supplied thread store contract. Not the original Droppy Code.
import Foundation
import Synchronization
import Testing

@testable import AIAssistantCore

/// A store whose first save is slow, to show that later saves still land after it.
private final class SlowFirstSaveStore: ThreadPersistence {
    let order = Mutex<[String]>([])
    let firstSave = Mutex(true)

    func loadDocument(threadID: UUID) async -> ThreadDocument? { nil }

    func saveDocument(_ document: ThreadDocument) async {
        let slow = firstSave.withLock { first -> Bool in
            defer { first = false }
            return first
        }
        if slow { try? await Task.sleep(for: .milliseconds(150)) }
        order.withLock { $0.append(slow ? "first" : "later") }
    }

    func saveThread(_ thread: ChatThread) async {
        let slow = firstSave.withLock { $0 }
        if slow { try? await Task.sleep(for: .milliseconds(100)) }
        order.withLock { $0.append(thread.title) }
    }
}

@MainActor struct ThreadPersistenceTests {
    @Test func historySavesNeverOvertakeEachOther() async throws {
        let suite = "thread-persistence-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        let store = SlowFirstSaveStore()
        let model = AssistantModel(
            settings: AssistantSettings(defaults: defaults), threads: [thread], threadPersistence: store)
        let runtime = model.runtime(for: thread.id)
        await runtime.ensureLoaded()

        runtime.saveNow()
        runtime.saveNow()
        await runtime.flushPersistence()

        #expect(store.order.withLock { $0 } == ["first", "later", "later"])
    }

    @Test func threadSettingsSavesNeverOvertakeEachOther() async throws {
        let suite = "thread-persistence-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let thread = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        let store = SlowFirstSaveStore()
        let model = AssistantModel(
            settings: AssistantSettings(defaults: defaults), threads: [thread], threadPersistence: store)

        model.updateThread(thread.id) { $0.title = "A" }
        model.updateThread(thread.id) { $0.title = "B" }
        for _ in 0..<100 where store.order.withLock({ $0.count }) < 2 { try await Task.sleep(for: .milliseconds(20)) }

        #expect(store.order.withLock { $0 } == ["A", "B"])
    }
}
