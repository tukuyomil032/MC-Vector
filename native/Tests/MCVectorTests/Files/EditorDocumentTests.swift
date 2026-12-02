// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("EditorDocument", .serialized)
@MainActor
struct EditorDocumentTests {
    private func textView(_ text: String = "") throws -> EditorTextView {
        let scrollView = EditorTextView.scrollableTextView()
        let view = try #require(scrollView.documentView as? EditorTextView)
        view.text = text
        return view
    }

    private func write(_ data: Data, to relative: String, in directory: URL) throws {
        let file = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    @Test func languageAndFormatComeFromTheFileName() {
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "config/server.yml", fileName: "server.yml", size: 1)
        #expect(document.language.displayName == "YAML")
        #expect(document.format?.rawValue == "yaml")
    }

    @Test func binaryFilesAreUnsupportedBeforeReading() async throws {
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "missing.jar", fileName: "server.jar", size: 0)

        await document.load()

        if case .unsupported = document.phase {
            #expect(!document.isEditable)
            #expect(document.initialText.isEmpty)
        } else {
            Issue.record("Binary files must be rejected before trying to read them")
        }
    }

    @Test func exactlyFiveMiBLoadsButOneByteMoreIsUnsupported() async throws {
        let (directory, relative) = try TestCore.workspace("editor-size-boundary")
        let limit = Int(EditorDocument.maxEditableBytes)
        let accepted = Data(repeating: 0x61, count: limit)
        let rejected = Data(repeating: 0x61, count: limit + 1)
        try write(accepted, to: "at-limit.txt", in: directory)
        try write(rejected, to: "over-limit.txt", in: directory)
        let atLimit = EditorDocument(
            serverID: TestCore.serverID,
            relativePath: "\(relative)/at-limit.txt",
            fileName: "at-limit.txt",
            size: UInt64(accepted.count)
        )
        let overLimit = EditorDocument(
            serverID: TestCore.serverID,
            relativePath: "\(relative)/over-limit.txt",
            fileName: "over-limit.txt",
            size: UInt64(rejected.count)
        )

        await atLimit.load()
        await overLimit.load()

        #expect(atLimit.phase == .ready)
        #expect(atLimit.initialText.utf8.count == limit)
        if case .unsupported = overLimit.phase {
            #expect(overLimit.initialText.isEmpty)
        } else {
            Issue.record("A file larger than 5 MiB must not be loaded")
        }
    }

    @Test func emptyTextFileLoadsAsAnEditableEmptyDocument() async throws {
        let (directory, relative) = try TestCore.workspace("editor-empty")
        try write(Data(), to: "empty.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/empty.txt", fileName: "empty.txt", size: 0)

        await document.load()

        #expect(document.phase == .ready)
        #expect(document.isEditable)
        #expect(document.initialText.isEmpty)
        #expect(!document.isDirty)
        #expect(!document.hasBOM)
        #expect(document.lineEnding == .lf)
        #expect(!document.mixedLineEndings)
    }

    @Test func oneByteBelowFiveMiBLoadsWithoutTruncating() async throws {
        let (directory, relative) = try TestCore.workspace("editor-below-limit")
        let bytes = Data(repeating: 0x61, count: Int(EditorDocument.maxEditableBytes) - 1)
        try write(bytes, to: "below.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/below.txt", fileName: "below.txt",
            size: UInt64(bytes.count))

        await document.load()

        #expect(document.phase == .ready)
        #expect(Data(document.initialText.utf8) == bytes)
        #expect(!document.isDirty)
    }

    @Test(arguments: [false, true])
    func pureCrLfRoundTripsWithAndWithoutBom(bom: Bool) async throws {
        let (directory, relative) = try TestCore.workspace("editor-crlf-roundtrip")
        let prefix: [UInt8] = bom ? [0xEF, 0xBB, 0xBF] : []
        let bytes = Data(prefix + Array("first\r\nsecond\r\n".utf8))
        try write(bytes, to: "lines.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/lines.txt", fileName: "lines.txt",
            size: UInt64(bytes.count))
        await document.load()
        #expect(document.phase == .ready)
        #expect(document.hasBOM == bom)
        #expect(document.lineEnding == .crlf)
        #expect(!document.mixedLineEndings)
        #expect(document.initialText == "first\nsecond\n")
        let view = try textView(document.initialText)
        document.attach(view)
        view.text = "updated\nsecond\n"
        document.textDidChange()

        #expect(await document.save(feedback: FeedbackCenter()))

        #expect(
            try Data(contentsOf: directory.appendingPathComponent("lines.txt"))
                == Data(prefix + Array("updated\r\nsecond\r\n".utf8)))
        #expect(!document.isDirty)
        #expect(!document.isSaving)
    }

    @Test func loadingAgainReplacesTheDirtyBaseline() async throws {
        let (directory, relative) = try TestCore.workspace("editor-reload-baseline")
        try write(Data("before".utf8), to: "file.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/file.txt", fileName: "file.txt", size: 6)
        await document.load()
        let view = try textView("unsaved")
        document.attach(view)
        document.textDidChange()
        #expect(document.isDirty)
        try write(Data("external".utf8), to: "file.txt", in: directory)

        await document.load()

        #expect(document.phase == .ready)
        #expect(document.initialText == "external")
        #expect(!document.isDirty)
        view.text = document.initialText
        document.textDidChange()
        #expect(!document.isDirty)
    }

    @Test func aFileThatGrowsPastTheCoreReadLimitIsUnsupported() async throws {
        let (directory, relative) = try TestCore.workspace("editor-core-size-limit")
        let bytes = Data(repeating: 0x61, count: 16 * 1024 * 1024 + 1)
        try write(bytes, to: "grown.txt", in: directory)
        // The file may grow after Files listed its original size.
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/grown.txt", fileName: "grown.txt", size: 1)

        await document.load()

        if case .unsupported = document.phase {
            #expect(document.initialText.isEmpty)
        } else {
            Issue.record("The core must reject a file that grew beyond its read limit")
        }
    }

    /// Used to open: only the listing's (stale) size was checked before reading.
    @Test func aFileThatGrowsPastTheEditorLimitIsUnsupported() async throws {
        let (directory, relative) = try TestCore.workspace("editor-stale-size")
        try write(
            Data(repeating: 0x61, count: Int(EditorDocument.maxEditableBytes) + 1),
            to: "grown.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/grown.txt", fileName: "grown.txt", size: 1)

        await document.load()

        if case .unsupported = document.phase {
            #expect(document.initialText.isEmpty)
        } else {
            Issue.record("The editor must apply its 5 MiB limit even when the listing size is stale")
        }
    }

    @Test func loadPreservesBomCrLfAndMixedEndingMetadataAndSaveUsesIt() async throws {
        let (directory, relative) = try TestCore.workspace("editor-bom-crlf")
        let original = Data([0xEF, 0xBB, 0xBF] + Array("a\r\nb\r\nc\n".utf8))
        try write(original, to: "config.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/config.txt", fileName: "config.txt",
            size: UInt64(original.count))

        await document.load()

        #expect(document.phase == .ready)
        #expect(document.initialText == "a\nb\nc\n")
        #expect(document.hasBOM)
        #expect(document.lineEnding == .crlf)
        #expect(document.mixedLineEndings)

        let view = try textView("a\nb\nc\n")
        document.attach(view)
        view.text = "a\nchanged\nc\n"
        document.textDidChange()
        #expect(document.isDirty)
        let feedback = FeedbackCenter()

        #expect(await document.save(feedback: feedback))

        let saved = try Data(contentsOf: directory.appendingPathComponent("config.txt"))
        #expect(saved == Data([0xEF, 0xBB, 0xBF] + Array("a\r\nchanged\r\nc\r\n".utf8)))
        #expect(!document.isDirty)
        #expect(feedback.toast?.title == L10n.t("files.toast.saved"))
        if case nil = feedback.modal {
            #expect(true)
        } else {
            Issue.record("A successful save must not show an error")
        }
    }

    @Test func savingAnLfFileDoesNotAddBomOrCrLf() async throws {
        let (directory, relative) = try TestCore.workspace("editor-lf-save")
        try write(Data("one\ntwo".utf8), to: "plain.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/plain.txt", fileName: "plain.txt", size: 7)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)
        view.text = "one\nupdated"
        document.textDidChange()

        #expect(await document.save(feedback: FeedbackCenter()))
        #expect(try Data(contentsOf: directory.appendingPathComponent("plain.txt")) == Data("one\nupdated".utf8))
        #expect(!document.hasBOM)
        #expect(document.lineEnding == .lf)
    }

    @Test func dirtyStateTracksEditsAndRevertingToTheBaseline() async throws {
        let (directory, relative) = try TestCore.workspace("editor-dirty")
        try write(Data("same".utf8), to: "state.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/state.txt", fileName: "state.txt", size: 4)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)

        document.textDidChange()
        #expect(!document.isDirty)
        view.text = "changed"
        document.textDidChange()
        #expect(document.isDirty)
        view.text = "same"
        document.textDidChange()
        #expect(!document.isDirty)
    }

    @Test func cursorPositionUsesOneBasedLinesAndUtf16Columns() async throws {
        let (directory, relative) = try TestCore.workspace("editor-cursor")
        try write(Data("a\n🙂x\nz".utf8), to: "cursor.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/cursor.txt", fileName: "cursor.txt", size: 9)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)

        view.textSelection = NSRange(location: 5, length: 0)
        document.selectionDidChange()
        #expect(document.line == 2)
        #expect(document.column == 4)

        view.textSelection = NSRange(location: 6, length: 0)
        document.selectionDidChange()
        #expect(document.line == 3)
        #expect(document.column == 1)

        view.textSelection = NSRange(location: 1, length: 0)
        document.selectionDidChange()
        #expect(document.line == 1)
        #expect(document.column == 2)
    }

    @Test func goToLineSelectsTheStartOfTheRequestedLineAndClampsAtEnd() async throws {
        let (directory, relative) = try TestCore.workspace("editor-go-to-line")
        try write(Data("first\nsecond\nthird".utf8), to: "lines.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/lines.txt", fileName: "lines.txt", size: 18)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)

        document.goTo(line: 2)
        #expect(view.textSelection == NSRange(location: 6, length: 0))
        document.goTo(line: 1)
        #expect(view.textSelection == NSRange(location: 0, length: 0))
        document.goTo(line: 99)
        #expect(view.textSelection == NSRange(location: 13, length: 0))
        document.goTo(line: 0)
        #expect(view.textSelection == NSRange(location: 0, length: 0))
    }

    @Test func invalidUtf8IsUnsupportedAndMissingFilesFail() async throws {
        let (directory, relative) = try TestCore.workspace("editor-read-errors")
        try write(Data([0xFF, 0xFE, 0x61]), to: "invalid.txt", in: directory)
        let invalid = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/invalid.txt", fileName: "invalid.txt", size: 3)
        let missing = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/missing.txt", fileName: "missing.txt", size: 0)

        await invalid.load()
        await missing.load()

        if case .unsupported = invalid.phase {
            #expect(invalid.initialText.isEmpty)
        } else {
            Issue.record("Invalid UTF-8 must be reported as unsupported text")
        }
        if case .failed = missing.phase {
            #expect(!missing.isEditable)
        } else {
            Issue.record("A missing text file must enter the failed phase")
        }
    }

    @Test func cleanAndUnsupportedDocumentsDoNotWrite() async throws {
        let (directory, relative) = try TestCore.workspace("editor-save-noop")
        let original = Data("unchanged".utf8)
        try write(original, to: "clean.txt", in: directory)
        let clean = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/clean.txt", fileName: "clean.txt", size: 9)
        await clean.load()
        let feedback = FeedbackCenter()

        #expect(await clean.save(feedback: feedback))
        #expect(try Data(contentsOf: directory.appendingPathComponent("clean.txt")) == original)
        #expect(feedback.toast == nil)

        let unsupported = EditorDocument(
            serverID: TestCore.serverID, relativePath: "missing.jar", fileName: "missing.jar", size: 0)
        await unsupported.load()
        #expect(await unsupported.save(feedback: feedback))
        #expect(feedback.toast == nil)
    }

    @Test func saveFailureKeepsEditsDirtyAndShowsAnError() async throws {
        let (directory, relative) = try TestCore.workspace("editor-save-failure")
        try write(Data("before".utf8), to: "nested/file.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/nested/file.txt", fileName: "file.txt", size: 6)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)
        view.text = "after"
        document.textDidChange()
        try FileManager.default.removeItem(at: directory)
        let feedback = FeedbackCenter()

        #expect(!(await document.save(feedback: feedback)))

        #expect(document.isDirty)
        if case .error = feedback.modal {
            #expect(true)
        } else {
            Issue.record("A failed save must show an error")
        }
    }

    @Test func unattachedDocumentDoesNotMoveWhenAskedToGoToALine() {
        let document = EditorDocument(
            serverID: "server-unattached", relativePath: "file.txt", fileName: "file.txt", size: 0)

        document.goTo(line: 2)
        document.textDidChange()
        document.selectionDidChange()

        #expect(document.line == 1)
        #expect(document.column == 1)
        #expect(!document.isDirty)
    }

    @Test func emptyDocumentAndTrailingNewlineHaveReachableLineStarts() async throws {
        let (directory, relative) = try TestCore.workspace("editor-line-edges")
        try write(Data(), to: "empty.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/empty.txt", fileName: "empty.txt", size: 0)
        await document.load()
        let view = try textView()
        document.attach(view)
        document.goTo(line: Int.max)
        #expect(view.textSelection == NSRange(location: 0, length: 0))
        view.text = "🙂\n"
        document.textDidChange()
        document.goTo(line: 2)
        #expect(view.textSelection == NSRange(location: 3, length: 0))
        document.selectionDidChange()
        #expect(document.line == 2)
        #expect(document.column == 1)
        document.goTo(line: -1)
        #expect(view.textSelection == NSRange(location: 0, length: 0))
    }
}
