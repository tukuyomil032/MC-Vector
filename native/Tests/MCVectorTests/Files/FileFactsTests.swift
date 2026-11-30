// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("TextFacts")
@MainActor
struct FileFactsTests {
    @Test func readsBomCrlfTextAndCountsLinesWithoutTheTrailingBreak() async throws {
        let (url, relative) = try TestCore.workspace("text-facts-bom")
        let bytes = Data([0xEF, 0xBB, 0xBF] + Array("first\r\nsecond\r\n".utf8))
        try bytes.write(to: url.appendingPathComponent("notes.txt"))
        let row = Fixtures.row("notes.txt", size: UInt64(bytes.count))

        let facts = try #require(
            await TextFacts.load(serverID: TestCore.serverID, relative: "\(relative)/notes.txt", row: row))

        #expect(facts.lines == 2)
        #expect(facts.hasBOM)
        #expect(facts.lineEnding == .crlf)
        #expect(!facts.mixed)
        #expect(facts.lineEndingKey == "native.files.lineEndings.crlf")
    }

    @Test func lineFactsCoverLfMixedAndEmptyDocuments() async throws {
        let (url, relative) = try TestCore.workspace("text-facts-lines")
        let lfText = "one\ntwo\n"
        let singleLine = "single line"
        let mixed = "one\r\ntwo\nthree\r\n"
        try TestDirectory.write(lfText, to: "lf.txt", in: url)
        try TestDirectory.write(singleLine, to: "single.txt", in: url)
        try TestDirectory.write(mixed, to: "mixed.txt", in: url)
        try TestDirectory.write("", to: "empty.txt", in: url)

        let lfFacts = try #require(
            await TextFacts.load(
                serverID: TestCore.serverID, relative: "\(relative)/lf.txt",
                row: Fixtures.row("lf.txt", size: UInt64(lfText.utf8.count))))
        let mixedFacts = try #require(
            await TextFacts.load(
                serverID: TestCore.serverID, relative: "\(relative)/mixed.txt",
                row: Fixtures.row("mixed.txt", size: UInt64(mixed.utf8.count))))
        let singleFacts = try #require(
            await TextFacts.load(
                serverID: TestCore.serverID, relative: "\(relative)/single.txt",
                row: Fixtures.row("single.txt", size: UInt64(singleLine.utf8.count))))
        let emptyFacts = try #require(
            await TextFacts.load(
                serverID: TestCore.serverID, relative: "\(relative)/empty.txt", row: Fixtures.row("empty.txt")))

        #expect(lfFacts.lines == 2)
        #expect(!lfFacts.hasBOM)
        #expect(lfFacts.lineEnding == .lf)
        #expect(!lfFacts.mixed)
        #expect(lfFacts.lineEndingKey == "native.files.lineEndings.lf")
        #expect(singleFacts.lines == 1)
        #expect(mixedFacts.lines == 3)
        #expect(mixedFacts.mixed)
        #expect(mixedFacts.lineEndingKey == "native.files.lineEndings.mixed")
        #expect(emptyFacts.lines == 0)
        #expect(emptyFacts.lineEndingKey == "native.files.lineEndings.lf")
    }

    @Test func aFileAtTheEditableSizeLimitStillProducesTextFacts() async throws {
        let (url, relative) = try TestCore.workspace("text-facts-size-limit")
        let bytes = Data(repeating: 0x61, count: Int(EditorDocument.maxEditableBytes))
        try bytes.write(to: url.appendingPathComponent("limit.txt"))
        let row = Fixtures.row("limit.txt", size: EditorDocument.maxEditableBytes)

        let facts = try #require(
            await TextFacts.load(serverID: TestCore.serverID, relative: "\(relative)/limit.txt", row: row))

        #expect(facts.lines == 1)
        #expect(!facts.hasBOM)
        #expect(!facts.mixed)
    }

    @Test func unsupportedKindsOversizedRowsAndReadFailuresHaveNoTextFacts() async throws {
        let (url, relative) = try TestCore.workspace("text-facts-unsupported")
        try Data([0xFF]).write(to: url.appendingPathComponent("invalid.txt"))

        let cases: [(String, FileRow)] = [
            ("missing.txt", Fixtures.row("missing.txt")),
            ("invalid.txt", Fixtures.row("invalid.txt", size: 1)),
            ("large.txt", Fixtures.row("large.txt", size: EditorDocument.maxEditableBytes + 1)),
            ("archive.jar", Fixtures.row("archive.jar")),
            ("world.dat", Fixtures.row("world.dat")),
            ("folder", Fixtures.row("folder", directory: true)),
        ]

        for (path, row) in cases {
            #expect(
                await TextFacts.load(serverID: TestCore.serverID, relative: "\(relative)/\(path)", row: row) == nil,
                "\(path)")
        }
    }
}
