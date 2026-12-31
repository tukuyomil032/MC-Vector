// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// EditorDocument when something else (the assistant, the server, another app) writes the open file.
@Suite("EditorDocument changed file", .serialized)
@MainActor
struct EditorDocumentChangedFileTests {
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

    /// A document on a file holding "one\ntwo\n", in a text view.
    private func opened(_ name: String) async throws -> (EditorDocument, EditorTextView, URL) {
        let (directory, relative) = try TestCore.workspace(name)
        try write(Data("one\ntwo\n".utf8), to: "file.txt", in: directory)
        let document = EditorDocument(
            serverID: TestCore.serverID, relativePath: "\(relative)/file.txt", fileName: "file.txt", size: 8)
        await document.load()
        let view = try textView(document.initialText)
        document.attach(view)
        return (document, view, directory.appendingPathComponent("file.txt"))
    }

    private func edit(_ document: EditorDocument, _ view: EditorTextView, _ text: String) {
        view.text = text
        document.textDidChange()
    }

    /// Saves while the file has changed on disk, and gives `answer` to the question.
    private func save(_ document: EditorDocument, answering answer: EditorDocument.ConflictAnswer) async -> Bool {
        let save = Task { await document.save(feedback: FeedbackCenter()) }
        for _ in 0..<500 where !document.isAskingAboutConflict { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(document.isAskingAboutConflict)
        document.answerConflict(answer)
        return await save.value
    }

    @Test func aChangeFromOutsideShowsWhenNothingIsUnsaved() async throws {
        let (document, view, file) = try await opened("editor-outside-reload")
        view.textSelection = NSRange(location: 5, length: 0)
        try Data("one\nTWO\nthree\n".utf8).write(to: file)

        await document.reloadIfUnedited()

        #expect(view.text == "one\nTWO\nthree\n")
        #expect(view.textSelection == NSRange(location: 5, length: 0))
        #expect(!document.isDirty)
        // The new text is what later edits are compared with, and saving asks nothing.
        edit(document, view, "mine\n")
        #expect(document.isDirty)
        #expect(await document.save(feedback: FeedbackCenter()))
        #expect(try Data(contentsOf: file) == Data("mine\n".utf8))
    }

    @Test func aShorterFileKeepsTheCaretInside() async throws {
        let (document, view, file) = try await opened("editor-outside-shorter")
        view.textSelection = NSRange(location: 8, length: 0)
        try Data("x".utf8).write(to: file)
        await document.reloadIfUnedited()
        #expect(view.text == "x")
        #expect(view.textSelection == NSRange(location: 1, length: 0))
    }

    @Test func aChangeFromOutsideNeverReplacesUnsavedEdits() async throws {
        let (document, view, file) = try await opened("editor-outside-dirty")
        edit(document, view, "mine\n")
        try Data("theirs\n".utf8).write(to: file)
        await document.reloadIfUnedited()
        #expect(view.text == "mine\n")
        #expect(document.isDirty)
    }

    @Test func overwritingAChangedFileSavesTheEdits() async throws {
        let (document, view, file) = try await opened("editor-conflict-overwrite")
        edit(document, view, "mine\n")
        try Data("theirs\n".utf8).write(to: file)
        #expect(await save(document, answering: .overwrite))
        #expect(try Data(contentsOf: file) == Data("mine\n".utf8))
        #expect(!document.isDirty)
    }

    @Test func reloadingAChangedFileShowsItAndWritesNothing() async throws {
        let (document, view, file) = try await opened("editor-conflict-reload")
        edit(document, view, "mine\n")
        try Data("theirs\n".utf8).write(to: file)
        #expect(!(await save(document, answering: .reload)))
        #expect(view.text == "theirs\n")
        #expect(!document.isDirty)
        #expect(try Data(contentsOf: file) == Data("theirs\n".utf8))
    }

    @Test func cancellingKeepsBothTheFileAndTheEdits() async throws {
        let (document, view, file) = try await opened("editor-conflict-cancel")
        edit(document, view, "mine\n")
        try Data("theirs\n".utf8).write(to: file)
        #expect(!(await save(document, answering: .cancel)))
        #expect(view.text == "mine\n")
        #expect(document.isDirty)
        #expect(!document.isSaving)
        #expect(try Data(contentsOf: file) == Data("theirs\n".utf8))
    }

    @Test func savingTwiceAsksNothing() async throws {
        let (document, view, file) = try await opened("editor-save-twice")
        // Pasted text can bring its own CRLF, which the core reads back as LF.
        edit(document, view, "one\r\ntwo\n")
        #expect(await document.save(feedback: FeedbackCenter()))
        edit(document, view, "one\r\ntwo\nthree\n")
        #expect(await document.save(feedback: FeedbackCenter()))
        #expect(!document.isDirty)
        #expect(try Data(contentsOf: file) == Data("one\r\ntwo\nthree\n".utf8))
    }
}
