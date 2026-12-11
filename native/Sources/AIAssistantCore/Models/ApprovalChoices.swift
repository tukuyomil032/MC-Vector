// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Store explicit approval options for matching MCP calls across providers. Not the original Droppy Code.
import Foundation

/// Additional choices made while approving an MCP request.
public struct ApprovalChoices: Codable, Equatable, Sendable {
    public var backupFirst: Bool?
    public var pluginVersionID: String?

    public init(backupFirst: Bool? = nil, pluginVersionID: String? = nil) {
        self.backupFirst = backupFirst
        self.pluginVersionID = pluginVersionID
    }

    public var isEmpty: Bool {
        backupFirst == nil && pluginVersionID == nil
    }
}

/// One-shot choices keyed by the tool call's name and canonical JSON arguments.
/// Both Claude and Codex tool handlers consume choices from the same actor instance.
public actor ApprovalChoiceStore {
    private struct Key: Hashable {
        let toolName: String
        let arguments: String
    }

    private var values: [Key: ApprovalChoices] = [:]

    public init() {}

    public func record(toolName: String, arguments: JSONValue, choices: ApprovalChoices) {
        guard !choices.isEmpty else { return }
        values[Key(toolName: Self.normalizedToolName(toolName), arguments: Self.canonicalJSON(arguments))] = choices
    }

    public func take(toolName: String, arguments: JSONValue) -> ApprovalChoices? {
        values.removeValue(
            forKey: Key(toolName: Self.normalizedToolName(toolName), arguments: Self.canonicalJSON(arguments)))
    }

    private static func normalizedToolName(_ toolName: String) -> String {
        AssistantToolPolicy.bareToolName(toolName)
    }

    private static func canonicalJSON(_ value: JSONValue) -> String {
        let data =
            (try? JSONSerialization.data(
                withJSONObject: value.foundationObject,
                options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]
            )) ?? Data("null".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
