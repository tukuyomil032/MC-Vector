// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Reads the keyboard shortcuts written in a source file, as "⌘⌥V"-style
/// strings, so tests can check that no key is registered twice.
enum ShortcutScan {
    /// `.keyboardShortcut("n", modifiers: [.command, .control])` and
    /// FilesShortcuts' `shortcut("d", .command)`. Keys given as an expression
    /// (e.g. `KeyEquivalent(mode.shortcut)`) are skipped.
    static func shortcuts(in relativePath: String) throws -> [String] {
        let url = TestDirectory.nativeDirectory.appendingPathComponent("Sources/MCVector/\(relativePath)")
        let text = try String(contentsOf: url, encoding: .utf8)
        let pattern =
            #"(?:keyboardShortcut|shortcut)\(\s*("[^"]*"|\.[a-zA-Z]+)\s*,\s*(?:modifiers:\s*)?(\[[^\]]*\]|\.[a-zA-Z]+)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let key = Range(match.range(at: 1), in: text), let mods = Range(match.range(at: 2), in: text)
            else { return nil }
            return name(key: String(text[key]), modifiers: String(text[mods]))
        }
    }

    static func name(key: String, modifiers: String) -> String {
        let order: [(String, String)] = [("control", "⌃"), ("option", "⌥"), ("shift", "⇧"), ("command", "⌘")]
        let symbols = order.filter { modifiers.contains(".\($0.0)") }.map(\.1).joined()
        let bare = key.hasPrefix("\"") ? String(key.dropFirst().dropLast()).uppercased() : key
        return symbols + bare
    }
}
