// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@testable import MCVector

@Suite("EditorAssistController")
struct EditorAssistControllerTests {
    @Test(arguments: Array("aZ09-_.:=\"[ "))
    func lettersDigitsAndKeyPunctuationOpenTheList(character: Character) {
        #expect(EditorAssistController.isTrigger(character))
    }

    @Test(arguments: Array("\n\t#{}]',;/!"))
    func otherCharactersDoNot(character: Character) {
        #expect(!EditorAssistController.isTrigger(character))
    }

    @Test func unicodeLettersCount() {
        #expect(EditorAssistController.isTrigger("あ"))
        #expect(EditorAssistController.isTrigger("é"))
    }

    @Test func aRangeIsTouchedInsideAndAtBothEnds() {
        let range = NSRange(location: 10, length: 5)
        #expect(EditorAssistController.touches(range, 10))
        #expect(EditorAssistController.touches(range, 12))
        #expect(EditorAssistController.touches(range, 15))
        #expect(!EditorAssistController.touches(range, 9))
        #expect(!EditorAssistController.touches(range, 16))
    }

    @Test func anEmptyRangeIsTouchedOnlyAtItsPlace() {
        let range = NSRange(location: 4, length: 0)
        #expect(EditorAssistController.touches(range, 4))
        #expect(!EditorAssistController.touches(range, 5))
    }
}

@Suite("DiagnosticText")
@MainActor
struct DiagnosticTextTests {
    private func diagnostic(_ kind: DiagnosticKind) -> Diagnostic {
        Diagnostic(id: "d", range: NSRange(location: 0, length: 1), line: 0, path: "a", kind: kind)
    }

    @Test func everyKindsMessageIsTranslated() {
        for key in [
            "native.editor.diagnostic.type", "native.editor.diagnostic.range", "native.editor.diagnostic.values",
            "native.editor.diagnostic.duplicate",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }

    @Test func theRangeMessageNamesItsPlaceholders() throws {
        let english = try #require(StringCatalog.entries["native.editor.diagnostic.range"]?.english)
        #expect(StringCatalog.placeholders(in: english) == ["min", "max"])
    }

    @Test func eachKindUsesItsOwnMessage() {
        // Without .lproj the key comes back, which tells the kinds apart.
        #expect(DiagnosticText.message(for: diagnostic(.duplicateKey)) == "native.editor.diagnostic.duplicate")
        #expect(
            DiagnosticText.message(for: diagnostic(.typeMismatch(expected: .int)))
                == "native.editor.diagnostic.type")
        #expect(
            DiagnosticText.message(for: diagnostic(.notAllowed(values: ["a"]))) == "native.editor.diagnostic.values")
        #expect(
            DiagnosticText.message(for: diagnostic(.outOfRange(min: 0, max: nil))) == "native.editor.diagnostic.range")
    }

    /// Used to trap: forge-common's max 9223372036854775807 is 2^63 as a Double.
    @Test func aRangeBeyondIntStillHasAMessage() {
        let message = DiagnosticText.message(
            for: diagnostic(.outOfRange(min: -9_223_372_036_854_775_808, max: 9_223_372_036_854_775_807)))
        #expect(message == "native.editor.diagnostic.range")
    }
}
