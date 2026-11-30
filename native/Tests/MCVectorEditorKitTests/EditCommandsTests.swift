// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@Suite("Editor line edit commands")
struct EditCommandsTests {
    @Test func commentToggleAddsAndRemovesCommentsAfterIndentation() throws {
        let text = "  enabled: true\n  mode: survival\n"
        let selection = NSRange(location: 0, length: (text as NSString).length)
        let commented = try #require(EditCommands.toggleComment(text: text, selection: selection, format: .yaml))
        let afterComment = applying(commented, to: text)
        #expect(afterComment == "  # enabled: true\n  # mode: survival\n")
        #expect(commented.selection == NSRange(location: 0, length: (afterComment as NSString).length))

        let uncommented = try #require(
            EditCommands.toggleComment(
                text: afterComment, selection: commented.selection, format: .yaml
            ))
        #expect(applying(uncommented, to: afterComment) == text)
    }

    @Test func commentToggleIgnoresFormatsWithoutLineComments() {
        let selection = NSRange(location: 0, length: 0)
        #expect(EditCommands.toggleComment(text: "{}", selection: selection, format: .json) == nil)
        #expect(EditCommands.toggleComment(text: "x", selection: selection, format: nil) == nil)
    }

    @Test func commentToggleChangesOnlySelectedLines() throws {
        let text = "first\nsecond\nthird"
        let selection = NSRange(location: 6, length: 7)  // second line and its newline
        let edit = try #require(EditCommands.toggleComment(text: text, selection: selection, format: .properties))
        #expect(applying(edit, to: text) == "first\n# second\nthird")
        #expect(edit.selection == NSRange(location: 8, length: 7))
    }

    @Test func indentAndOutdentPreserveSelectedTextUsingUTF16Offsets() throws {
        let text = "🌱\nalpha\nbeta"
        let source = text as NSString
        let beta = source.range(of: "beta")
        let indented = EditCommands.indent(text: text, selection: beta, unit: "  ")
        let afterIndent = applying(indented, to: text)
        #expect(afterIndent == "🌱\nalpha\n  beta")
        #expect(indented.selection == NSRange(location: beta.location + 2, length: beta.length))

        let outdented = EditCommands.outdent(text: afterIndent, selection: indented.selection, unit: "  ")
        #expect(applying(outdented, to: afterIndent) == text)
        #expect(outdented.selection == beta)
    }

    @Test func indentAndOutdentUpdateMultilineSelection() {
        let text = "before\none\ntwo\nafter"
        let selection = NSRange(location: 7, length: 7)
        let indented = EditCommands.indent(text: text, selection: selection, unit: "  ")
        let afterIndent = applying(indented, to: text)
        #expect(afterIndent == "before\n  one\n  two\nafter")
        #expect(indented.selection == NSRange(location: 9, length: 9))

        let outdented = EditCommands.outdent(text: afterIndent, selection: indented.selection, unit: "  ")
        #expect(applying(outdented, to: afterIndent) == text)
        #expect(outdented.selection == selection)
    }

    @Test func indentSelectionAtCRLFBoundaryDoesNotIncludeFollowingLine() {
        let text = "one\r\ntwo\r\nthree"
        let edit = EditCommands.indent(text: text, selection: NSRange(location: 0, length: 5), unit: "  ")
        #expect(applying(edit, to: text) == "  one\r\ntwo\r\nthree")
    }

    @Test func outdentRemovesPartialSpaceIndentAndLeavesUnindentedLinesAlone() {
        let text = "  one\n x\nthree"
        let edit = EditCommands.outdent(
            text: text, selection: NSRange(location: 0, length: (text as NSString).length), unit: "    ")
        #expect(applying(edit, to: text) == "one\nx\nthree")
    }

    @Test func indentUnitUsesFormatDefaults() {
        #expect(EditCommands.indentUnit(for: .yaml) == "  ")
        #expect(EditCommands.indentUnit(for: .json) == "  ")
        #expect(EditCommands.indentUnit(for: .toml) == "    ")
        #expect(EditCommands.indentUnit(for: .properties) == "    ")
        #expect(EditCommands.indentUnit(for: nil) == "\t")
    }

    @Test func commentToggleSupportsEveryLineCommentFormatAndCommentPrefix() throws {
        for format in [ConfigFormat.properties, .yaml, .toml] {
            let text = " \tvalue = true"
            let selection = NSRange(location: 0, length: (text as NSString).length)
            let commented = try #require(EditCommands.toggleComment(text: text, selection: selection, format: format))
            #expect(applying(commented, to: text) == " \t# value = true")
        }

        let tabComment = " \t#\tvalue"
        let tabUncommented = try #require(
            EditCommands.toggleComment(
                text: tabComment, selection: NSRange(location: 0, length: (tabComment as NSString).length),
                format: .yaml))
        #expect(applying(tabUncommented, to: tabComment) == " \tvalue")

        let bareComment = "#value"
        let uncommented = try #require(
            EditCommands.toggleComment(
                text: bareComment, selection: NSRange(location: 0, length: (bareComment as NSString).length),
                format: .toml))
        #expect(applying(uncommented, to: bareComment) == "value")
    }

    @Test func commentToggleLeavesBlankLinesAndUncommentsOnlyWhenAllContentIsCommented() throws {
        let allCommented = "  \n\t# first\n\n  #\tsecond\n#third"
        let selection = NSRange(location: 0, length: (allCommented as NSString).length)
        let uncommented = try #require(
            EditCommands.toggleComment(text: allCommented, selection: selection, format: .yaml))
        #expect(applying(uncommented, to: allCommented) == "  \n\tfirst\n\n  second\nthird")

        let mixed = "# already\n plain\n\n"
        let mixedSelection = NSRange(location: 0, length: (mixed as NSString).length)
        let commented = try #require(
            EditCommands.toggleComment(text: mixed, selection: mixedSelection, format: .properties))
        #expect(applying(commented, to: mixed) == "# # already\n # plain\n\n")
    }

    @Test func commentToggleOnAnEmptyDocumentAndBlankLineReturnsUnchangedEdits() throws {
        let empty = try #require(
            EditCommands.toggleComment(
                text: "", selection: NSRange(location: NSNotFound, length: NSNotFound), format: .yaml))
        #expect(empty.range == NSRange(location: 0, length: 0))
        #expect(empty.replacement.isEmpty)
        #expect(empty.selection == NSRange(location: 0, length: 0))

        let text = " \t\nnext"
        let blank = try #require(
            EditCommands.toggleComment(text: text, selection: NSRange(location: 0, length: 0), format: .yaml))
        #expect(applying(blank, to: text) == text)
        #expect(blank.selection == NSRange(location: 0, length: 0))
    }

    @Test func indentAndOutdentHandleInvalidSelectionsEmptyUnitsAndTabs() {
        let text = "one\ntwo"
        let notFound = EditCommands.indent(
            text: text, selection: NSRange(location: NSNotFound, length: NSNotFound), unit: " ")
        #expect(applying(notFound, to: text) == " one\ntwo")
        #expect(notFound.selection == NSRange(location: 1, length: 0))

        let negative = EditCommands.indent(
            text: text, selection: NSRange(location: -5, length: -2), unit: " ")
        #expect(applying(negative, to: text) == " one\ntwo")
        #expect(negative.selection == NSRange(location: 1, length: 0))

        let outOfBounds = EditCommands.indent(
            text: "one", selection: NSRange(location: 20, length: 5), unit: "  ")
        #expect(applying(outOfBounds, to: "one") == "  one")
        #expect(outOfBounds.selection == NSRange(location: 5, length: 0))

        let textWithTabs = "  alpha\n\tbeta\n x"
        let fullSelection = NSRange(location: 0, length: (textWithTabs as NSString).length)
        let unchangedIndent = EditCommands.indent(text: textWithTabs, selection: fullSelection, unit: "")
        #expect(applying(unchangedIndent, to: textWithTabs) == textWithTabs)
        let tabOutdent = EditCommands.outdent(text: textWithTabs, selection: fullSelection, unit: "\t")
        #expect(applying(tabOutdent, to: textWithTabs) == "  alpha\nbeta\n x")
        let unsupportedOutdent = EditCommands.outdent(
            text: "--value", selection: NSRange(location: 0, length: 6), unit: "-->")
        #expect(applying(unsupportedOutdent, to: "--value") == "--value")
    }
}
