// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Added a host-supplied store for thread histories and thread settings. Not the original Droppy Code.
import Foundation

/// Where a host keeps conversations. Without one, the runtime writes Droppy-style files under
/// `StoragePaths`; MC-Vector supplies one that files each conversation under its server.
public protocol ThreadPersistence: Sendable {
    func loadDocument(threadID: UUID) async -> ThreadDocument?
    func saveDocument(_ document: ThreadDocument) async
    /// The thread's own settings (provider, model, provider session id), kept apart from its history.
    func saveThread(_ thread: ChatThread) async
}
