// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import FilesKit

@Suite("FilesKit strings")
@MainActor
struct FilesKitStringsTests {
    @Test func matchesTheAppCatalogInEnglishAndJapanese() throws {
        let englishEntries = try entries(for: "en")
        let japaneseEntries = try entries(for: "ja")
        let sharedKeys = Set(englishEntries.keys).intersection(StringCatalog.entries.keys)
        let english = FilesStrings(language: { "en" }, rootName: { "the server folder" })
        let japanese = FilesStrings(language: { "ja" }, rootName: { "サーバーフォルダ" })

        #expect(sharedKeys.count == 84)
        for key in sharedKeys {
            guard let catalog = StringCatalog.entries[key] else { continue }
            if let expected = catalog.english {
                #expect(english(key) == expected, "English text differs for \(key)")
            }
            if let expected = catalog.japanese {
                #expect(japanese(key) == expected, "Japanese text differs for \(key)")
            }
        }
        #expect(Set(englishEntries.keys) == Set(japaneseEntries.keys))
    }

    private func entries(for language: String) throws -> [String: String] {
        let directory = try #require(FilesKitResources.bundle.url(forResource: language, withExtension: "lproj"))
        let data = try Data(contentsOf: directory.appendingPathComponent("Localizable.strings"))
        let propertyList = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try #require(propertyList as? [String: String])
    }
}
