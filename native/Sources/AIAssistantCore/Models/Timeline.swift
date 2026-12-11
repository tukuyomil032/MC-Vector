// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported timeline value types for the separate UI module; Removed Hydra, checkpoints, change statistics, and token ledger records. Not the original Droppy Code.
import Foundation
import ImageIO

public struct TimelineItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var turnID: UUID?
    public var date: Date
    public var content: Content

    public init(id: String = UUID().uuidString, turnID: UUID?, date: Date = .now, content: Content) {
        self.id = id
        self.turnID = turnID
        self.date = date
        self.content = content
    }

    public enum Content: Codable, Hashable, Sendable {
        case user(UserMessage)
        case assistant(AssistantMessage)
        case reasoning(ReasoningBlock)
        case tool(ToolCall)
        case plan(ProposedPlan)
        case todos([TodoStep])
        case notice(Notice)
        case turnEnd(TurnSummary)
    }

    /// A thinking block with nothing to read, as a redacted stream leaves behind.
    public var isEmptyReasoning: Bool {
        guard case .reasoning(let block) = content else { return false }
        return block.text.trimmed.isEmpty
    }
}

extension TimelineItem {
    /// Model-written prose with its long dashes flattened, for threads stored by a
    /// build that cleaned text only as it arrived. The user's own words, tool output
    /// and notices are not the model's writing and are left exactly as they were.
    public var cleanedOfEmDashes: TimelineItem {
        var item = self
        switch item.content {
        case .assistant(var message):
            message.text = TextCleanup.withoutEmDashes(message.text)
            item.content = .assistant(message)
        case .reasoning(var block):
            block.text = TextCleanup.withoutEmDashes(block.text)
            item.content = .reasoning(block)
        case .plan(var plan):
            plan.markdown = TextCleanup.withoutEmDashes(plan.markdown)
            item.content = .plan(plan)
        default:
            break
        }
        return item
    }
}

public struct UserMessage: Codable, Hashable, Sendable {
    public var text: String
    public var attachments: [Attachment] = []

}

/// One queued follow-up prompt. Sent as a direct user chat message once the
/// running turn finishes, so the user can steer the chat while it works and
/// stack several follow-ups that run one after another.
public struct FollowUpPrompt: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var attachments: [Attachment] = []
    public var createdAt = Date.now
    /// Prompts sharing a bundle sit together, show one number and go out as one
    /// message (see `ThreadRuntime.bundleFollowUp`).
    public var bundleID: UUID? = nil

    public var isEmpty: Bool {
        attachments.isEmpty && !text.contains { !$0.isWhitespace }
    }
}

public struct Attachment: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var path: String
    public var mimeType: String

    public init(id: UUID = UUID(), name: String, path: String, mimeType: String) {
        self.id = id
        self.name = name
        self.path = path
        self.mimeType = mimeType
    }

    public var url: URL { URL(fileURLWithPath: path) }
    public var isImage: Bool { mimeType.hasPrefix("image/") }

    /// The images among the attachments with their bytes as base64, read and encoded off
    /// the main actor: a photo is megabytes, and its string a third larger again. A photo
    /// past `maxPixelSize` on its longest side is downscaled to a JPEG here, once, so
    /// every provider and every token count gets the smaller copy.
    @concurrent
    static func base64Images(_ attachments: [Attachment]) async -> [(image: Attachment, base64: String)] {
        attachments.compactMap { attachment in
            guard attachment.isImage, let data = try? Data(contentsOf: attachment.url) else { return nil }
            let downscaled = downscaledJPEG(data)
            var sent = attachment
            if downscaled != nil { sent.mimeType = "image/jpeg" }
            return (sent, (downscaled ?? data).base64EncodedString())
        }
    }

    /// The longest side a photo may keep on its way to a provider.
    private static let maxPixelSize = 2000

    /// A JPEG of the image at no more than `maxPixelSize` on its longest side, or nil for
    /// an image already that small or one ImageIO cannot read, which keeps its own bytes.
    /// The thumbnail is generated with its transform applied, so an orientation flag does
    /// not reach the provider as a sideways photo.
    private static func downscaledJPEG(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            max(width, height) > maxPixelSize
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let output = CFDataCreateMutable(nil, 0),
            let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

public struct AssistantMessage: Codable, Hashable, Sendable {
    public var text: String
    public var isStreaming = false
}

public struct ReasoningBlock: Codable, Hashable, Sendable {
    public var text: String
    public var isStreaming = false
}

public struct ToolCall: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case command
        case read
        case edit
        case search
        case web
        case mcp
        case agent
        case other
    }

    public enum Status: String, Codable, Sendable {
        case running
        case completed
        case failed
        case declined
    }

    static let outputLimit = 60_000

    public var kind: Kind
    public var title: String
    public var detail: String?
    public var output = ""
    public var status: Status = .running
    public var exitCode: Int?
    public var edits: [FileEdit] = []
    public var startedAt = Date.now
    public var finishedAt: Date?

    mutating func appendOutput(_ text: String) {
        output += text
        trimOutput()
    }

    mutating func setOutput(_ text: String) {
        output = text
        trimOutput()
    }

    mutating func finish(_ status: Status) {
        self.status = status
        if finishedAt == nil { finishedAt = .now }
    }

    private mutating func trimOutput() {
        guard output.utf8.count > Self.outputLimit else { return }
        output = "…" + String(output.suffix(Self.outputLimit / 2))
    }
}

public struct FileEdit: Codable, Hashable, Sendable {
    public var path: String
    public var diff: String?
    public var additions = 0
    public var deletions = 0
}

public struct ProposedPlan: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        case drafting
        case proposed
        case accepted
        case dismissed
    }

    public var markdown: String
    public var state: State
}

public struct TodoStep: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending
        case active
        case done
    }

    public var text: String
    public var status: Status
}

public struct Notice: Codable, Hashable, Sendable {
    public enum Level: String, Codable, Sendable {
        case info
        case warning
        case error
    }

    public var level: Level
    public var message: String
}

public enum TurnStatus: String, Codable, Sendable {
    case running
    case completed
    case interrupted
    case failed
}

public struct TurnSummary: Codable, Hashable, Sendable {
    public var turnID: UUID
    public var status: TurnStatus
    public var duration: TimeInterval
}

public struct TurnRecord: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var index: Int
    public var providerTurnID: String?
    public var startedAt = Date.now
    public var completedAt: Date?
    public var status: TurnStatus = .running
    public var userItemID: String?
    /// Provider message anchor used for resend.
    public var providerAnchor: String?

}

extension TurnRecord {
    /// Read field by field, so a turn stored by an earlier build, which knew nothing of
    /// the newest of them, still reads as the turn it was rather than being dropped.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.value(.id, default: UUID())
        index = container.value(.index, default: 0)
        providerTurnID = container.value(.providerTurnID, default: nil)
        startedAt = container.value(.startedAt, default: Date.now)
        completedAt = container.value(.completedAt, default: nil)
        status = container.value(.status, default: .running)
        userItemID = container.value(.userItemID, default: nil)
        providerAnchor = container.value(.providerAnchor, default: nil)
    }
}

public struct ContextUsage: Codable, Hashable, Sendable {
    public var usedTokens: Int
    public var windowTokens: Int?

    public var fraction: Double? {
        guard let windowTokens, windowTokens > 0 else { return nil }
        return min(1, Double(usedTokens) / Double(windowTokens))
    }
}

public struct ThreadDocument: Codable, Equatable, Sendable {
    public var threadID: UUID
    public var items: [TimelineItem] = []
    public var turns: [TurnRecord] = []
    public var usage: ContextUsage?
    public var followUps: [FollowUpPrompt] = []
    /// The forwarded chat this thread continues, when the user opened it with one. Nil for
    /// a thread that started here. Optional, so threads stored before it still decode.
    public var continuation: ThreadContinuation? = nil

    public init(threadID: UUID) {
        self.threadID = threadID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threadID = try container.decode(UUID.self, forKey: .threadID)
        items = container.value(.items, default: [Lenient<TimelineItem>]()).compactMap(\.value)
        turns = container.value(.turns, default: [Lenient<TurnRecord>]()).compactMap(\.value)
        usage = container.value(.usage, default: nil)
        followUps = container.value(.followUps, default: [Lenient<FollowUpPrompt>]()).compactMap(\.value)
        continuation = container.value(.continuation, default: nil)
    }
}
