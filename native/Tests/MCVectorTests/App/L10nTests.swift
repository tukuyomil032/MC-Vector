// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("L10n")
struct L10nTests {
    // MARK: Lookup (the test bundle has no .lproj, so keys come back as text)

    @Test func aMissingKeyFallsBackToTheKeyItself() {
        #expect(L10n.t("test.no.such.key") == "test.no.such.key")
    }

    @Test func optionalIsNilWhenNoLanguageHasTheKey() {
        #expect(L10n.optional("test.no.such.key") == nil)
    }

    @Test func helpLooksUpTheNativeHelpKey() {
        #expect(L10n.help("test.no.such.row") == nil)
    }

    @Test func englishFallsBackToTheKey() {
        #expect(L10n.english("test.no.such.key") == "test.no.such.key")
    }

    @Test func placeholdersAreReplacedByName() {
        #expect(L10n.t("Hi {name}, {count} left", ["name": "Ann", "count": 3]) == "Hi Ann, 3 left")
    }

    @Test func doubleBracePlaceholdersAreReplacedToo() {
        #expect(L10n.t("v{{version}} ready", ["version": "2.1.0"]) == "v2.1.0 ready")
    }

    @Test func everyOccurrenceIsReplacedAndUnknownNamesStay() {
        #expect(L10n.t("{a}-{a}-{b}", ["a": 1]) == "1-1-{b}")
    }

    @Test func extraArgumentsAreIgnored() {
        #expect(L10n.t("plain", ["unused": "x"]) == "plain")
    }

    // MARK: Language selection

    @Test func anUnsupportedLocaleFallsBackToASupportedLanguage() {
        let state = LanguageState()
        state.apply(locale: "fr")
        #expect(L10n.supported.contains(state.language))
    }

    @Test(arguments: L10n.supported)
    func aSupportedLocaleIsUsedAsIs(locale: String) {
        let state = LanguageState()
        state.apply(locale: locale)
        #expect(state.language == locale)
    }

    @Test func noLocaleFollowsTheSystemAmongTheSupportedOnes() {
        let state = LanguageState()
        state.apply(locale: nil)
        #expect(L10n.supported.contains(state.language))
    }

    // MARK: The string catalog

    @Test func theCatalogIsReadable() {
        #expect(StringCatalog.entries.count > 1000)
    }

    @Test func everyKeyHasEnglishAndJapanese() {
        let missing = StringCatalog.entries.filter {
            $0.value.english?.isEmpty != false || $0.value.japanese?.isEmpty != false
        }
        #expect(missing.isEmpty, "keys without both languages: \(missing.keys.sorted().prefix(20))")
    }

    @Test func englishAndJapaneseUseTheSamePlaceholders() {
        let mismatched = StringCatalog.entries.compactMap { key, entry -> String? in
            guard let english = entry.english, let japanese = entry.japanese else { return nil }
            let en = StringCatalog.placeholders(in: english)
            let ja = StringCatalog.placeholders(in: japanese)
            return en == ja ? nil : "\(key): en=\(en.sorted()) ja=\(ja.sorted())"
        }
        #expect(mismatched.isEmpty, "\(mismatched.sorted().prefix(20))")
    }

    @Test(arguments: ["MCVector", "GlassKit", "MCVectorCore"])
    func everyKeyTheCodeUsesIsInTheCatalog(module: String) {
        let keys = StringCatalog.literalKeys(inModule: module)
        let missing = keys.filter { StringCatalog.entries[$0.key] == nil }
            .map { "\($0.key) (\($0.file))" }
        #expect(Set(missing).isEmpty, "\(Set(missing).sorted())")
    }

    @Test func theKeyScannerFindsTheCallsItShould() {
        #expect(StringCatalog.literalKeys(inModule: "MCVector").contains { $0.key == "common.delete" })
    }

    @Test func placeholderScannerReadsBothForms() {
        #expect(StringCatalog.placeholders(in: "{a} {{b}} {} {not a name} {c_1}") == ["a", "b", "c_1"])
    }
}
