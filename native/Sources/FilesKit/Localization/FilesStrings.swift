// SPDX-License-Identifier: MIT

import Foundation

@MainActor
package struct FilesStrings {
    private static let missing = "\u{0}missing"

    private let language: () -> String
    private let rootName: (() -> String)?
    private let englishBundle: Bundle
    private let japaneseBundle: Bundle

    package init(language: @escaping () -> String, rootName: (() -> String)?) {
        self.language = language
        self.rootName = rootName
        englishBundle = FilesStringsBundles.english
        japaneseBundle = FilesStringsBundles.japanese
    }

    init(language: @escaping () -> String, rootName: (() -> String)?, bundle: Bundle) {
        self.language = language
        self.rootName = rootName
        englishBundle = Self.localizedBundle("en", in: bundle)
        japaneseBundle = Self.localizedBundle("ja", in: bundle)
    }

    package func callAsFunction(
        _ key: String,
        _ args: [String: any CustomStringConvertible] = [:]
    ) -> String {
        let languageCode = language()
        let text = template(for: key, languageCode: languageCode)
        var replacements = args.map { ($0.key, $0.value.description) }
        replacements.removeAll { $0.0 == "root" }
        replacements.append(("root", rootName?() ?? template(for: "files.root.default", languageCode: languageCode)))
        return Self.substitute(text, replacements: replacements)
    }

    package func message(for error: any Error) -> String {
        guard let error = error as? FilesError else { return error.localizedDescription }
        if let message = error.message { return message }
        return self("files.error.\(error.code.rawValue)")
    }

    static func substitute(_ template: String, replacements: [(String, String)]) -> String {
        var result = ""
        var cursor = template.startIndex

        while cursor < template.endIndex {
            guard template[cursor] == "{",
                let closing = template[template.index(after: cursor)...].firstIndex(of: "}")
            else {
                result.append(template[cursor])
                cursor = template.index(after: cursor)
                continue
            }

            let nameStart = template.index(after: cursor)
            let name = String(template[nameStart..<closing])
            if let replacement = replacements.first(where: { $0.0 == name }) {
                result += replacement.1
            } else {
                result += template[cursor...closing]
            }
            cursor = template.index(after: closing)
        }

        return result
    }

    private func template(for key: String, languageCode: String) -> String {
        let requested = languageCode == "ja" ? japaneseBundle : englishBundle
        let localized = requested.localizedString(forKey: key, value: Self.missing, table: nil)
        if localized != Self.missing { return localized }

        if languageCode == "ja" {
            let english = englishBundle.localizedString(forKey: key, value: Self.missing, table: nil)
            if english != Self.missing { return english }
        }
        return key
    }

    fileprivate static func localizedBundle(_ language: String, in bundle: Bundle) -> Bundle {
        guard let url = bundle.url(forResource: language, withExtension: "lproj"),
            let localizedBundle = Bundle(url: url)
        else {
            return bundle
        }
        return localizedBundle
    }
}

@MainActor
private enum FilesStringsBundles {
    static let english = FilesStrings.localizedBundle("en", in: FilesKitResources.bundle)
    static let japanese = FilesStrings.localizedBundle("ja", in: FilesKitResources.bundle)
}
