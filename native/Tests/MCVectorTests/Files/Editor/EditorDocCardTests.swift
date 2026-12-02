// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import MCVectorEditorKit
import Testing

@testable import MCVector

@Suite("EditorDocCard")
struct EditorDocCardTests {
    private func entry(
        default value: JSONValue? = nil, min: Double? = nil, max: Double? = nil, values: [String]? = nil,
        since: String? = nil, until: String? = nil
    ) -> SchemaEntry {
        SchemaEntry(
            path: "a.b", type: .int, default: value, min: min, max: max, values: values, since: since, until: until,
            doc: LocalizedText(en: "Doc", ja: "説明"))
    }

    @Test func wholeNumbersDropTheirDecimals() {
        #expect(EditorDocCard.number(20) == "20")
        #expect(EditorDocCard.number(-1) == "-1")
        #expect(EditorDocCard.number(0.5) == "0.5")
    }

    /// forge-common.json's general.channelListLimit has max 9223372036854775807,
    /// which is 2^63 as a Double: Int(_:) trapped while drawing its card.
    @Test func numbersBeyondIntStillShow() {
        #expect(!EditorDocCard.number(9_223_372_036_854_775_807).isEmpty)
        #expect(!EditorDocCard.number(1e300).isEmpty)
        #expect(!EditorDocCard.number(-1e300).isEmpty)
    }

    @Test func nonFiniteNumbersStillShow() {
        #expect(!EditorDocCard.number(.infinity).isEmpty)
        #expect(!EditorDocCard.number(.nan).isEmpty)
    }

    @Test func everySchemaBoundCanBeShown() throws {
        let folder = TestDirectory.nativeDirectory.appendingPathComponent("Resources/ConfigSchemas")
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "json" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let regex = try NSRegularExpression(pattern: #""(?:min|max)"\s*:\s*(-?[0-9.eE+]+)"#)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text), let value = Double(text[range]) else { continue }
                #expect(!EditorDocCard.number(value).isEmpty, "\(file.lastPathComponent): \(value)")
            }
        }
    }

    @Test func rangesShowOpenEndsAsAnEllipsis() {
        #expect(EditorDocCard.rangeText(min: 0, max: 20) == "0 – 20")
        #expect(EditorDocCard.rangeText(min: 1, max: nil) == "1 – …")
        #expect(EditorDocCard.rangeText(min: nil, max: 2.5) == "… – 2.5")
    }

    @Test func factsShowWhenAnyFactIsKnown() {
        #expect(!EditorDocCard.hasFacts(entry()))
        #expect(!EditorDocCard.hasFacts(entry(values: [])))
        #expect(EditorDocCard.hasFacts(entry(default: .number(1))))
        #expect(EditorDocCard.hasFacts(entry(min: 0)))
        #expect(EditorDocCard.hasFacts(entry(max: 0)))
        #expect(EditorDocCard.hasFacts(entry(values: ["a"])))
        #expect(EditorDocCard.hasFacts(entry(since: "1.20")))
        #expect(EditorDocCard.hasFacts(entry(until: "1.21")))
    }

    @Test func theFactTitlesAreTranslated() {
        for key in [
            "native.editor.doc.default", "native.editor.doc.range", "native.editor.doc.values",
            "native.editor.doc.since", "native.editor.doc.until",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}

@Suite("FlowLayout")
struct FlowLayoutTests {
    let chip = CGSize(width: 30, height: 10)

    @Test func childrenGoLeftToRightWithSpacing() {
        let frames = FlowLayout.frames([chip, chip, chip], width: 200, spacing: 4)
        #expect(frames.map(\.minX) == [0, 34, 68])
        #expect(frames.allSatisfy { $0.minY == 0 })
        #expect(FlowLayout.fittingSize(frames, width: 200) == CGSize(width: 98, height: 10))
    }

    @Test func aChildThatWouldCrossTheWidthStartsANewLine() {
        let frames = FlowLayout.frames([chip, chip, chip], width: 70, spacing: 4)
        #expect(frames.map(\.minX) == [0, 34, 0])
        #expect(frames.map(\.minY) == [0, 0, 14])
        #expect(FlowLayout.fittingSize(frames, width: 70) == CGSize(width: 64, height: 24))
    }

    @Test func aLineTakesItsTallestChild() {
        let frames = FlowLayout.frames(
            [CGSize(width: 30, height: 10), CGSize(width: 30, height: 20), chip], width: 70, spacing: 4)
        #expect(frames[2].minY == 24)
    }

    @Test func aChildWiderThanTheLineStillGetsOne() {
        let frames = FlowLayout.frames([CGSize(width: 100, height: 10), chip], width: 50, spacing: 4)
        #expect(frames.map(\.minY) == [0, 14])
        #expect(FlowLayout.fittingSize(frames, width: 50).width == 50)
    }

    @Test func nothingTakesNoSpace() {
        #expect(FlowLayout.fittingSize(FlowLayout.frames([], width: 100, spacing: 4), width: 100) == .zero)
    }
}
