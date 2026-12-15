// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added for the host's capture tooling (debug builds only). Not the original Droppy Code.

#if DEBUG
    import Foundation

    extension ChatRuntime {
        /// Capture tooling: asks for approval of an MCP tool call the way Claude Code does
        /// (`ClaudeSession.handleControlRequest`: the tool's name as the title, its `path` as the
        /// detail, Approve and Decline), through the same path as a live request. The tool
        /// permission applies, the host's preview provider prepares the preview, and the composer
        /// shows the real approval card.
        public func requestApprovalForCapture(id: String, toolName: String, input: JSONValue) {
            handle(
                .approval(
                    ApprovalRequest(
                        id: id,
                        kind: .tool,
                        title: toolName,
                        detail: input["path"]?.string,
                        reason: nil,
                        options: [
                            .init(id: "allow", title: "Approve", role: .approve),
                            .init(id: "deny", title: "Decline", role: .decline),
                        ],
                        toolName: toolName,
                        toolInput: input,
                        toolItemID: nil
                    )))
        }
    }
#endif
