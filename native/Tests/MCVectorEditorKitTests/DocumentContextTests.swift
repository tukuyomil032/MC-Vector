// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Document context primitives")
struct DocumentContextTests {
    @Test func cursorAndOccurrenceFlagsDefaultToFalse() {
        let cursor = EditorCursorContext(
            path: ["server", "port"], range: NSRange(location: 4, length: 2),
            isValue: true, prefix: "25", rawValue: "25565", siblings: ["name"],
            isHeader: false, isBlockScalar: false, line: 3)
        let occurrence = EditorOccurrence(
            path: ["server", "port"], keyRange: NSRange(location: 0, length: 4),
            valueRange: NSRange(location: 5, length: 5), rawValue: "25565", line: 2)

        #expect(cursor.isComment == false)
        #expect(cursor.path == ["server", "port"])
        #expect(cursor.range == NSRange(location: 4, length: 2))
        #expect(cursor.siblings == ["name"])
        #expect(occurrence.isDuplicate == false)
        #expect(occurrence.line == 2)
    }

    @Test func explicitlySetCommentAndDuplicateFlagsAreRetained() {
        let cursor = EditorCursorContext(
            path: [], range: NSRange(location: 0, length: 0), isValue: false,
            prefix: "", rawValue: nil, siblings: [], isHeader: false,
            isBlockScalar: false, line: 0, isComment: true)
        let occurrence = EditorOccurrence(
            path: ["uuid"], keyRange: NSRange(location: 1, length: 6),
            valueRange: NSRange(location: 9, length: 1), rawValue: "2", line: 0, isDuplicate: true)

        #expect(cursor.isComment)
        #expect(occurrence.isDuplicate)
    }
}
