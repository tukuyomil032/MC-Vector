// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite("Files strings")
@MainActor
struct FilesStringsTests {
    @Test func missingJapaneseTextFallsBackToEnglishThenToTheKey() throws {
        let bundle = try makeBundle([
            "en": ["test.known": "English text", "files.root.default": "the folder"],
            "ja": ["files.root.default": "フォルダ"],
        ])
        let strings = FilesStrings(language: { "ja" }, rootName: nil, bundle: bundle)

        #expect(strings("test.known") == "English text")
        #expect(strings("test.missing") == "test.missing")
    }

    @Test func unsupportedLanguageUsesEnglish() {
        let english = FilesStrings(language: { "en" }, rootName: nil)
        let unsupported = FilesStrings(language: { "fr" }, rootName: nil)

        #expect(unsupported("native.files.copyItems") == english("native.files.copyItems"))
    }

    @Test func replacesNamedArguments() {
        let strings = FilesStrings(language: { "en" }, rootName: nil)

        #expect(strings("native.files.itemCount", ["count": 7]) == "7 items")
    }

    @Test func replacementTextIsNotScannedAgain() {
        let result = FilesStrings.substitute(
            "{name} and {other}",
            replacements: [("name", "{other}"), ("other", "done")]
        )

        #expect(result == "{other} and done")
    }

    @Test func fillsRootFromTheConfigurationOrLocalizedDefault() {
        let english = FilesStrings(language: { "en" }, rootName: { "the selected folder" })
        let japanese = FilesStrings(language: { "ja" }, rootName: { "選択したフォルダ" })
        let englishDefault = FilesStrings(language: { "en" }, rootName: nil)
        let japaneseDefault = FilesStrings(language: { "ja" }, rootName: nil)

        #expect(english("native.files.undo.error.outsideRoot") == "The item is outside the selected folder.")
        #expect(japanese("native.files.undo.error.outsideRoot") == "項目が選択したフォルダの外にあります。")
        #expect(englishDefault("native.files.undo.error.outsideRoot") == "The item is outside the folder.")
        #expect(japaneseDefault("native.files.undo.error.outsideRoot") == "項目がフォルダの外にあります。")
    }

    @Test func localizationsHaveTheSameKeysAndPlaceholders() throws {
        let english = try entries(for: "en")
        let japanese = try entries(for: "ja")

        #expect(Set(english.keys) == Set(japanese.keys))
        for key in english.keys {
            #expect(placeholders(in: english[key] ?? "") == placeholders(in: japanese[key] ?? ""), "\(key)")
        }

        for code in FilesError.Code.allCases {
            let key = "files.error.\(code.rawValue)"
            #expect(english[key] != nil, "Missing English text for \(code.rawValue)")
            #expect(japanese[key] != nil, "Missing Japanese text for \(code.rawValue)")
        }
    }

    @Test func errorMessagesPreferProvidedTextAndUseLocalizedCodeText() {
        let strings = FilesStrings(language: { "en" }, rootName: nil)

        #expect(strings.message(for: FilesError(.failed, message: "Provided text")) == "Provided text")
        #expect(strings.message(for: FilesError(.notFound)) == "The item could not be found.")
        #expect(strings.message(for: LocalizedTestError()) == "Localized detail")
    }

    private func makeBundle(_ localizations: [String: [String: String]]) throws -> Bundle {
        let bundleURL = try TestDirectory.make("strings.bundle")
        let info = """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>test.fileskit.strings</string>
            <key>CFBundlePackageType</key><string>BNDL</string>
            </dict></plist>
            """
        try TestDirectory.write(info, to: "Info.plist", in: bundleURL)

        for (language, values) in localizations {
            let directory = bundleURL.appendingPathComponent("\(language).lproj", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
            try data.write(to: directory.appendingPathComponent("Localizable.strings"))
        }

        return try #require(Bundle(url: bundleURL))
    }

    private func entries(for language: String) throws -> [String: String] {
        let directory = try #require(FilesKitResources.bundle.url(forResource: language, withExtension: "lproj"))
        let data = try Data(contentsOf: directory.appendingPathComponent("Localizable.strings"))
        let propertyList = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try #require(propertyList as? [String: String])
    }

    private func placeholders(in text: String) -> Set<String> {
        var names = Set<String>()
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            let start = rest.index(after: open)
            guard let close = rest[start...].firstIndex(of: "}") else { break }
            let name = rest[start..<close]
            if !name.isEmpty { names.insert(String(name)) }
            rest = rest[rest.index(after: close)...]
        }
        return names
    }
}

private struct LocalizedTestError: LocalizedError {
    var errorDescription: String? { "Localized detail" }
}
