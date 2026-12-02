// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Document line ranges")
struct DocumentContextLinesTests {
    @Test func sourceLineClampsOffsetsAndExcludesLineEndings() {
        let source = "one\r\ntwo\n" as NSString
        let first = DocumentContext.sourceLine(source, at: 0)
        let firstCRLF = DocumentContext.sourceLine(source, at: 3)
        let second = DocumentContext.sourceLine(source, at: 5)
        let beyondEnd = DocumentContext.sourceLine(source, at: source.length + 5)

        #expect(DocumentContext.string(source, first.range) == "one")
        #expect(first.range == NSRange(location: 0, length: 3))
        #expect(DocumentContext.string(source, firstCRLF.range) == "one")
        #expect(DocumentContext.string(source, second.range) == "two")
        #expect(beyondEnd.range == NSRange(location: source.length, length: 0))
    }

    @Test func previousAndNextLineSkipCRLFSeparators() {
        let source = "one\r\ntwo\nthree" as NSString
        let first = DocumentContext.sourceLine(source, at: 1)
        let second = DocumentContext.nextLine(source, after: first)
        let previous = DocumentContext.previousLine(source, before: 5)

        #expect(second.map { DocumentContext.string(source, $0.range) } == "two")
        #expect(previous.map { DocumentContext.string(source, $0.range) } == "one")
        #expect(DocumentContext.previousLine(source, before: 0) == nil)
        #expect(DocumentContext.nextLine(source, after: DocumentContext.sourceLine(source, at: source.length)) == nil)
    }

    @Test func forEachLineSkipsEmptyInputAndNumbersNonemptyLines() {
        var emptyLines: [SourceLine] = []
        DocumentContext.forEachLine("" as NSString) { emptyLines.append($0) }
        #expect(emptyLines.isEmpty)

        let source = "one\r\ntwo\nthree\n" as NSString
        var lines: [SourceLine] = []
        DocumentContext.forEachLine(source) { lines.append($0) }
        #expect(lines.map { DocumentContext.string(source, $0.range) } == ["one", "two", "three"])
        #expect(lines.map(\.number) == [0, 1, 2])
    }

    @Test func sourceLineInitializerClampsRangeLengthToSourceBounds() {
        let source = "short" as NSString
        let valid = SourceLine(source: source, range: NSRange(location: 2, length: 99), number: 7)
        let pastEnd = SourceLine(source: source, range: NSRange(location: 9, length: 2), number: 8)

        #expect(valid.range == NSRange(location: 2, length: 3))
        #expect(pastEnd.range == NSRange(location: 9, length: 0))
        #expect(valid.number == 7)
    }
}
