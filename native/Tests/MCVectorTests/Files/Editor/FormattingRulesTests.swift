// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorEditorKit
import Testing

@testable import MCVector

@Suite("FormattingRules")
struct FormattingRulesTests {
    private func indent(_ previous: String, _ current: String = "", format: ConfigFormat? = .json) -> String {
        FormattingRules.indentation(after: previous, before: current, unit: "  ", format: format)
    }

    // MARK: Pairs

    @Test func jsonClosesBracesBracketsParenthesesAndDoubleQuotes() {
        #expect(FormattingRules.pairs(for: .json).map(\.open) == ["{", "[", "(", "\""])
    }

    @Test(arguments: [ConfigFormat.yaml, .toml])
    func yamlAndTomlAlsoCloseSingleQuotes(format: ConfigFormat) {
        #expect(FormattingRules.pairs(for: format).map(\.open) == ["[", "{", "\"", "'"])
    }

    @Test func propertiesCloseOnlyDoubleQuotesAndPlainTextNothing() {
        #expect(FormattingRules.pairs(for: .properties).map(\.open) == ["\""])
        #expect(FormattingRules.pairs(for: nil).isEmpty)
    }

    @Test(arguments: [ConfigFormat.json, .yaml, .toml, .properties])
    func everyPairClosesWithItsMatch(format: ConfigFormat) {
        let closing = ["{": "}", "[": "]", "(": ")", "\"": "\"", "'": "'"]
        for pair in FormattingRules.pairs(for: format) {
            #expect(closing[pair.open] == pair.close)
        }
    }

    // MARK: Indentation

    @Test func aNewLineKeepsThePreviousIndentation() {
        #expect(indent("    \"a\": 1,") == "    ")
        #expect(indent("\t\tkey = value", format: .toml) == "\t\t")
        #expect(indent("plain") == "")
    }

    @Test func anOpeningBraceOrBracketGoesOneDeeper() {
        #expect(indent("  \"pack\": {") == "    ")
        #expect(indent("[", format: .toml) == "  ")
        #expect(indent("{   ") == "  ")
    }

    @Test func aYamlKeyWithNoValueGoesOneDeeper() {
        #expect(indent("settings:", format: .yaml) == "  ")
        #expect(indent("  view-distance: 10", format: .yaml) == "  ")
    }

    @Test func aColonOnlyCountsInYaml() {
        #expect(indent("settings:", format: .properties) == "")
        #expect(indent("settings:", format: .toml) == "")
    }

    @Test func aClosingBraceOrBracketGoesOneShallower() {
        #expect(indent("    \"a\": 1", "  }") == "  ")
        #expect(indent("  [", "]") == "  ")
    }

    @Test func openingAndClosingOnTheSameStepCancelOut() {
        #expect(indent("{", "}") == "")
    }

    @Test func closingWithNothingToRemoveStaysPut() {
        #expect(indent("x", "}") == "")
        #expect(FormattingRules.indentation(after: "\tx", before: "}", unit: "  ", format: .json) == "\t")
    }
}
