// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported chat thread properties for the separate UI module; Kept threads; removed projects, worktrees, sidebar state, and Hydra. Not the original Droppy Code.
import Foundation

public struct ChatThread: Codable, Identifiable, Hashable, Sendable {
    public static let untitled = "New thread"

    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var provider: ProviderKind
    public var model: String?
    public var effort: String?
    public var fastMode: Bool
    public var runtimeMode: RuntimeMode
    public var interactionMode: InteractionMode
    public var providerSessionID: String?
    public var providerResumeAt: String?
    var needsContextRebuild = false
    public var isPinned: Bool
    public var isArchived: Bool
    public var hasUnread: Bool
    public var hasCustomTitle: Bool
    var didAttemptTitleGeneration = false
    public var lastStatus: TurnStatus?
    public init(
        provider: ProviderKind, model: String?, effort: String?, runtimeMode: RuntimeMode, fastMode: Bool = false
    ) {
        id = UUID()
        title = Self.untitled
        createdAt = .now
        updatedAt = .now
        self.provider = provider
        self.model = model
        self.effort = effort
        self.fastMode = fastMode
        self.runtimeMode = runtimeMode
        interactionMode = .build
        isPinned = false
        isArchived = false
        hasUnread = false
        hasCustomTitle = false
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = container.value(.title, default: Self.untitled)
        createdAt = container.value(.createdAt, default: .now)
        updatedAt = container.value(.updatedAt, default: createdAt)
        provider = container.value(.provider, default: .codex)
        model = container.value(.model, default: nil)
        effort = container.value(.effort, default: nil)
        fastMode = container.value(.fastMode, default: false)
        // `value` swallows a type mismatch as well as a missing key, so a mode that
        // cannot be read falls back to the one that asks before it acts: a thread must
        // never quietly come back from disk with full access to the machine.
        runtimeMode = container.value(.runtimeMode, default: .supervised)
        interactionMode = container.value(.interactionMode, default: .build)
        providerSessionID = container.value(.providerSessionID, default: nil)
        providerResumeAt = container.value(.providerResumeAt, default: nil)
        needsContextRebuild = container.value(.needsContextRebuild, default: false)
        isPinned = container.value(.isPinned, default: false)
        isArchived = container.value(.isArchived, default: false)
        hasUnread = container.value(.hasUnread, default: false)
        hasCustomTitle = container.value(.hasCustomTitle, default: false)
        didAttemptTitleGeneration = container.value(.didAttemptTitleGeneration, default: false)
        lastStatus = container.value(.lastStatus, default: nil)

    }
}

struct Library: Codable, Sendable {
    var threads: [ChatThread] = []

    init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threads = container.value(.threads, default: [Lenient<ChatThread>]()).compactMap(\.value)
    }
}
