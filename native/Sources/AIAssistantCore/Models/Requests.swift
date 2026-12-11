// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported approval and question values for the separate UI module; Added MCP approval tool name and input for proposed server changes. Not the original Droppy Code.
import Foundation

/// A provider asking for permission before it acts.
public struct ApprovalRequest: Identifiable, Sendable {
    public enum Kind: Sendable {
        case command
        case fileChange
        case tool
        case permissions
        case plan
    }

    public struct Option: Identifiable, Hashable, Sendable {
        public enum Role: Sendable {
            case approve
            case approveAlways
            case decline
            case cancel
        }

        public var id: String
        public var title: String
        public var role: Role
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String?
    public var reason: String?
    public var options: [Option]
    public var toolName: String? = nil
    public var toolInput: JSONValue? = nil
    public var toolItemID: String?

    public var headline: String {
        switch kind {
        case .command: "Run this command?"
        case .fileChange: "Apply these changes?"
        case .tool: "Allow this action?"
        case .permissions: "Grant extra access?"
        case .plan: "Ready to build this plan?"
        }
    }

    public var symbol: String {
        switch kind {
        case .command: "terminal"
        case .fileChange: "doc.badge.plus"
        case .tool: "wrench.and.screwdriver"
        case .permissions: "lock.shield"
        case .plan: "checklist"
        }
    }
}

/// A provider asking the user to choose or type an answer.
public struct QuestionRequest: Identifiable, Sendable {
    public struct Question: Identifiable, Hashable, Sendable {
        public var id: String
        public var header: String
        public var prompt: String
        public var choices: [Choice]
        public var allowsMultiple: Bool
        public var allowsOther: Bool
        public var isSecret: Bool
    }

    public struct Choice: Hashable, Sendable {
        public var label: String
        public var detail: String?
    }

    public var id: String
    public var questions: [Question]
}
