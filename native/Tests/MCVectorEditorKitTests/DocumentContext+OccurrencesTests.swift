// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Document occurrences")
struct DocumentContextOccurrencesTests {
    @Test func propertyOccurrencesSkipBlankAndCommentLinesAndKeepRanges() {
        let text = "# top\nserver-port= 25565 # note\nempty:\n=ignored\n"
        let source = text as NSString
        let occurrences = DocumentContext.propertyOccurrences(source)

        #expect(occurrences.map(\.path) == [["server-port"], ["empty"]])
        #expect(occurrences.map(\.rawValue) == ["25565 # note", ""])
        #expect(occurrences.map(\.line) == [1, 2])
        #expect(DocumentContext.string(source, occurrences[0].keyRange) == "server-port")
        #expect(DocumentContext.string(source, occurrences[0].valueRange) == "25565 # note")
    }

    @Test func yamlOccurrencesBuildNestedPathsAndSkipBlockScalarContents() {
        let source =
            "settings:\n  mode: survival\n  description: |\n    mode: ignored\n  enabled:\n    child: true\n"
            as NSString
        let occurrences = DocumentContext.yamlOccurrences(source)

        #expect(
            occurrences.map(\.path) == [
                ["settings"], ["settings", "mode"], ["settings", "description"],
                ["settings", "enabled"], ["settings", "enabled", "child"],
            ])
        #expect(occurrences[2].rawValue == "|")
        #expect(occurrences[3].rawValue.isEmpty)
        #expect(occurrences[4].rawValue == "true")
    }

    @Test func tomlOccurrencesTrackTablesArrayTablesAndQuotedDottedKeys() {
        let source =
            "root.value = 1\n[server]\n\"display.name\" = \"Hub\"\n[[plugins]]\nname = \"Core\" # comment\n" as NSString
        let occurrences = DocumentContext.tomlOccurrences(source)

        #expect(
            occurrences.map(\.path) == [
                ["root", "value"], ["server", "display.name"], ["plugins", "[]", "name"],
            ])
        #expect(occurrences.map(\.rawValue) == ["1", "\"Hub\"", "\"Core\""])
        #expect(occurrences.map(\.line) == [0, 2, 4])
    }
}
