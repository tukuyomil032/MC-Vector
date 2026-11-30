// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// native/Resources/Localizable.xcstrings, read directly: the test bundle has
/// no compiled .lproj, so L10n falls back to keys there.
enum StringCatalog {
    struct Entry {
        let english: String?
        let japanese: String?
    }

    static let entries: [String: Entry] = {
        let url = TestDirectory.nativeDirectory.appendingPathComponent("Resources/Localizable.xcstrings")
        guard let data = try? Data(contentsOf: url),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let strings = root["strings"] as? [String: Any]
        else { return [:] }
        return strings.reduce(into: [:]) { result, item in
            let localizations = (item.value as? [String: Any])?["localizations"] as? [String: Any]
            func value(_ language: String) -> String? {
                ((localizations?[language] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
            }
            result[item.key] = Entry(english: value("en"), japanese: value("ja"))
        }
    }()

    /// `{name}` and `{{name}}` placeholders in `text`.
    static func placeholders(in text: String) -> Set<String> {
        var names = Set<String>()
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            let after = rest[rest.index(after: open)...].drop { $0 == "{" }
            guard let close = after.firstIndex(of: "}") else { break }
            let name = after[..<close]
            if !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
                names.insert(String(name))
            }
            rest = after[after.index(after: close)...]
        }
        return names
    }

    /// Keys passed as string literals to L10n in `Sources/<module>`, with the
    /// file they appear in. Keys built at runtime (interpolation) are skipped.
    static func literalKeys(inModule module: String) -> [(key: String, file: String)] {
        let root = TestDirectory.nativeDirectory.appendingPathComponent("Sources/\(module)")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        let pattern = try? NSRegularExpression(
            pattern: #"L10n\.(?:t|optional|english|help)\(\s*"([A-Za-z0-9_.\-]+)""#)
        var found: [(String, String)] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            guard let text = try? String(contentsOf: url, encoding: .utf8), let pattern else { continue }
            // Comments show example calls; only code counts.
            for line in text.split(separator: "\n") {
                let trimmed = line.drop { $0 == " " }
                if trimmed.hasPrefix("//") { continue }
                let line = String(line)
                let range = NSRange(line.startIndex..., in: line)
                for match in pattern.matches(in: line, range: range) {
                    guard let keyRange = Range(match.range(at: 1), in: line) else { continue }
                    found.append((String(line[keyRange]), url.lastPathComponent))
                }
            }
        }
        return found
    }
}
