// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Edits the text of a `server.properties` file the way a hand edit would: existing keys change
/// in place, new keys go at the end, comments and order stay. Used for approval previews, so the
/// user sees the diff before anything is written.
enum PropertiesText {
    /// Checks a property key and value the same way for the tool and its preview.
    static func validate(changes: [String: String]) throws {
        for (key, value) in changes {
            guard !key.isEmpty,
                !key.contains(where: { $0 == "=" || $0 == ":" || $0 == "#" || $0 == "!" || $0.isWhitespace })
            else {
                throw ToolArgumentError("Property key '\(key)' is not valid.")
            }
            guard !value.contains(where: \.isNewline) else {
                throw ToolArgumentError("The value of \(key) must be a single line.")
            }
        }
    }

    static func apply(_ changes: [String: String], to text: String) -> String {
        var pending = changes
        var lines = text.components(separatedBy: "\n")
        for index in lines.indices {
            let line = lines[index]
            let hadCarriageReturn = line.hasSuffix("\r")
            let body = hadCarriageReturn ? String(line.dropLast()) : line
            let trimmed = body.drop(while: { $0 == " " || $0 == "\t" })
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("!"),
                let separator = trimmed.firstIndex(where: { $0 == "=" || $0 == ":" })
            else { continue }
            let key = trimmed[..<separator].trimmingCharacters(in: .whitespaces)
            guard let value = pending.removeValue(forKey: key) else { continue }
            lines[index] = "\(key)=\(value)" + (hadCarriageReturn ? "\r" : "")
        }
        guard !pending.isEmpty else { return lines.joined(separator: "\n") }
        // Drop the empty element a trailing newline leaves, append, and restore the newline.
        let endsWithNewline = lines.last == ""
        if endsWithNewline { lines.removeLast() }
        for key in pending.keys.sorted() { lines.append("\(key)=\(pending[key] ?? "")") }
        if endsWithNewline || text.isEmpty { lines.append("") }
        return lines.joined(separator: "\n")
    }
}
