// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Kept Claude and Codex models; removed other providers and slash commands; exported presentation and model catalog values for the assistant UI; the chip names the model "Default" stands for and leaves out an unset effort. Not the original Droppy Code.
import Foundation

public enum ProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex, claude
    case appleIntelligence = "apple"

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .appleIntelligence: "Apple Intelligence"
        }
    }
    public var executableName: String? { usesExecutable ? rawValue : nil }
    public var iconName: String { "provider-" + rawValue }
    public var loginCommand: String? {
        switch self {
        case .codex: "codex login"
        case .claude: "claude auth login"
        case .appleIntelligence: nil
        }
    }
    public var installURL: URL? {
        switch self {
        case .codex: URL(string: "https://developers.openai.com/codex/cli")
        case .claude: URL(string: "https://claude.com/product/claude-code")
        case .appleIntelligence: nil
        }
    }
    var isAPIKeyBased: Bool { false }
    var acceptsAPIKey: Bool { false }
    public var usesExecutable: Bool { self != .appleIntelligence }
    public var supportsModels: Bool { self != .appleIntelligence }
    public var supportsEffort: Bool { self != .appleIntelligence }
    public var supportsFastMode: Bool { self != .appleIntelligence }
    public var supportsPlanMode: Bool { self != .appleIntelligence }
    public var supportsSandbox: Bool { self != .appleIntelligence }
    public var supportsImages: Bool { self != .appleIntelligence }
    public var requiresSignIn: Bool { self != .appleIntelligence }
    public var supportsRewind: Bool { true }
}

public enum RuntimeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case supervised
    case autoAcceptEdits
    case auto
    case fullAccess

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .supervised: "Supervised"
        case .autoAcceptEdits: "Auto-accept edits"
        case .auto: "Auto"
        case .fullAccess: "Full access"
        }
    }

    public var summary: String {
        switch self {
        case .supervised: "Asks before commands and file changes"
        case .autoAcceptEdits: "Edits files freely, asks before other actions"
        case .auto: "The provider's reviewer approves routine actions"
        case .fullAccess: "Runs commands and edits without asking"
        }
    }

    public var symbol: String {
        switch self {
        case .supervised: "hand.raised"
        case .autoAcceptEdits: "pencil.line"
        case .auto: "wand.and.sparkles"
        case .fullAccess: "lock.open"
        }
    }
}

public enum InteractionMode: String, Codable, Sendable {
    case build
    case plan
}

public struct ModelOption: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var detail: String?
    public var efforts: [String]
    public var defaultEffort: String?
    public var isDefault: Bool
    /// The service tier that makes this model fast, when its provider offers one.
    public var fastTier: String?

    public init(
        id: String,
        name: String,
        detail: String? = nil,
        efforts: [String] = [],
        defaultEffort: String? = nil,
        isDefault: Bool = false,
        fastTier: String? = nil
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.efforts = efforts
        self.defaultEffort = defaultEffort
        self.isDefault = isDefault
        self.fastTier = fastTier
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        efforts = try container.decodeIfPresent([String].self, forKey: .efforts) ?? []
        defaultEffort = try container.decodeIfPresent(String.self, forKey: .defaultEffort)
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        fastTier = try container.decodeIfPresent(String.self, forKey: .fastTier)
    }

    public var supportsFast: Bool { fastTier != nil }

    /// The name as the picker shows it, such as "5.6 Terra" for "GPT-5.6-Terra".
    public var shortName: String {
        var trimmed = name
        if trimmed.lowercased().hasPrefix("gpt-") { trimmed = String(trimmed.dropFirst(4)) }
        return trimmed.replacingOccurrences(of: "-", with: " ")
    }

    /// The name at its shortest, for the composer chip, where the provider's icon already
    /// says whose model it is: "Opus" for "Opus (1M context)", "3.8 Flash" for "Gemini 3.8
    /// Flash", "V4.1 Flash" as is. Parentheticals and dashed or dotted descriptions go, then
    /// the vendor's own name when it leads. The picker keeps `shortName` and `detail`.
    public var chipName: String {
        var text = shortName
        for separator in [" (", " · ", " — ", " – ", " - ", ": "] {
            if let range = text.range(of: separator) { text = String(text[..<range.lowerBound]) }
        }
        let lowered = text.lowercased()
        for vendor in [
            "claude ", "gpt ", "gemini ", "deepseek ", "openai ", "anthropic ", "google ", "meta ", "muse ", "glm ",
        ] {
            if lowered.hasPrefix(vendor), text.count > vendor.count {
                text = String(text.dropFirst(vendor.count))
                break
            }
        }
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? shortName : cleaned
    }

    /// MC-Vector: the composer chip's name. The CLI's "Default (recommended)" model names the
    /// model it stands for at the start of its detail ("Opus 5.5 · Best for…"); the chip shows
    /// that instead of "Default".
    public var resolvedChipName: String {
        guard id == "default", let detail, let range = detail.range(of: " · ") else { return chipName }
        let model = detail[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        return model.isEmpty ? chipName : model
    }

    /// MC-Vector: the effort for the chip, or nil when none was picked and the CLI names no
    /// default (the chip then shows no "Default" next to the model).
    public static func chipEffortTitle(_ effort: String?, defaultEffort: String?) -> String? {
        guard let effort = effort ?? defaultEffort, !effort.isEmpty else { return nil }
        return effortTitle(effort)
    }

    public static func effortTitle(_ effort: String) -> String {
        switch effort {
        case "xhigh", "extra-high": "Extra High"
        case "": "Default"
        default: effort.prefix(1).uppercased() + effort.dropFirst()
        }
    }
}
