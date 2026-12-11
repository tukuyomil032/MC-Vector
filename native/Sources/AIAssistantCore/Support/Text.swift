// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported shared UI support across modules; Removed diff calculation and original app state directory names. Not the original Droppy Code.
import Foundation

enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Assistant Lab"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
}

public enum TextCleanup {
    static func stripANSI(_ text: String) -> String {
        text.replacing(#/\x1B\[[0-9;?]*[ -/]*[@-~]/#, with: "")
    }

    /// The last meaningful lines of process output, for error messages.
    static func lastLines(_ text: String, count: Int = 4) -> String? {
        let lines = stripANSI(text)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        return lines.suffix(count).joined(separator: "\n")
    }

    public static func singleLine(_ text: String, limit: Int = 120) -> String {
        let remaining = text.drop(while: \.isNewline)
        let end = remaining.firstIndex(where: \.isNewline) ?? remaining.endIndex
        let line = remaining[..<end].trimmingCharacters(in: .whitespaces)
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    /// Model prose never ships an em dash. It is the tell of a machine-written
    /// paragraph, so every string a model writes for the thread passes through here:
    /// replies as they stream and as they land, thinking, plans, generated titles and
    /// commit messages. The dash becomes a plain hyphen with the spacing around it kept,
    /// so "works — every time" reads "works - every time" and "ships—sometimes" reads
    /// "ships-sometimes".
    ///
    /// The en dash stays: it is the correct mark in a range, as in "lines 10–20".
    static func withoutEmDashes(_ text: String) -> String {
        guard mayContainEmDash(text), text.contains(where: { isEmDash($0) }) else { return text }
        return String(text.map { isEmDash($0) ? "-" : $0 })
    }

    /// Whether any dash scalar is in the bytes, checked without walking graphemes: every
    /// streamed delta and every stored message passes through here, and model prose is
    /// full of other E2-led scalars (curly quotes, ellipses, en dashes) that made the
    /// lead-byte test alone let most of it through to the slow path.
    private static func mayContainEmDash(_ text: String) -> Bool {
        var utf8 = text.utf8.makeIterator()
        while let byte = utf8.next() {
            guard byte == 0xE2, let second = utf8.next() else { continue }
            if second == 0x80 {
                // U+2014 and U+2015: E2 80 94, E2 80 95.
                guard let third = utf8.next() else { return false }
                if third == 0x94 || third == 0x95 { return true }
            } else if second == 0xB8 {
                // U+2E3A and U+2E3B: E2 B8 BA, E2 B8 BB.
                guard let third = utf8.next() else { return false }
                if third == 0xBA || third == 0xBB { return true }
            }
        }
        return false
    }

    /// The em dash and its longer relatives: the horizontal bar, and the two- and
    /// three-em dashes.
    private static func isEmDash(_ character: Character) -> Bool {
        switch character {
        case "\u{2014}", "\u{2015}", "\u{2E3A}", "\u{2E3B}": true
        default: false
        }
    }
}

extension String {
    public var nilIfEmpty: String? { isEmpty ? nil : self }

    /// The string without leading or trailing whitespace and newlines. The one trim
    /// every call site means; narrower sets keep `trimmingCharacters(in:)`.
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
