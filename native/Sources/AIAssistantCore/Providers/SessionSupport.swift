// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained provider path and shell display helpers. Not the original Droppy Code.
import Foundation

enum ToolTitles {
    static func relativePath(_ path: String, to directory: String) -> String {
        let root = URL(fileURLWithPath: directory).standardizedFileURL.path
        let target = URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: directory)).standardizedFileURL.path
        guard target.hasPrefix(root + "/") else { return path }
        return String(target.dropFirst(root.count + 1))
    }

    static func unwrapShell(_ command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["/bin/zsh -lc ", "/bin/bash -lc ", "zsh -lc ", "bash -lc "] where trimmed.hasPrefix(prefix) {
            let payload = String(trimmed.dropFirst(prefix.count))
            if payload.count >= 2, payload.first == "'", payload.last == "'" {
                return String(payload.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
            }
            return payload
        }
        return trimmed
    }
}
