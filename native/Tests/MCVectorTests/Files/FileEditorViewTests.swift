// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FileEditorView")
struct FileEditorViewTests {
    @Test(arguments: [("1", 1), (" 42 ", 42), ("100000", 100_000)])
    func lineNumbersFromOneAreRead(text: String, line: Int) {
        #expect(FileEditorView.lineNumber(text) == line)
    }

    @Test(arguments: ["0", "-3", "", "abc", "1.5", "1 2"])
    func otherInputIsNotALine(text: String) {
        #expect(FileEditorView.lineNumber(text) == nil)
    }

    @Test func closingWaitsForASaveInFlight() {
        #expect(FileEditorView.closeAction(isSaving: true, isDirty: true) == .wait)
        #expect(FileEditorView.closeAction(isSaving: true, isDirty: false) == .wait)
    }

    @Test func unsavedChangesAskBeforeClosing() {
        #expect(FileEditorView.closeAction(isSaving: false, isDirty: true) == .ask)
    }

    @Test func aCleanEditorClosesAtOnce() {
        #expect(FileEditorView.closeAction(isSaving: false, isDirty: false) == .close)
    }

    @Test func nbtFilesOpenInTheTagTree() {
        #expect(OpenedFile(relative: "world/level.dat", name: "level.dat", size: 10).isNbt)
        #expect(!OpenedFile(relative: "server.properties", name: "server.properties", size: 10).isNbt)
    }

    @Test func openedFilesCompareByEverything() {
        let file = OpenedFile(relative: "a.yml", name: "a.yml", size: 1)
        #expect(file == OpenedFile(relative: "a.yml", name: "a.yml", size: 1))
        #expect(file != OpenedFile(relative: "a.yml", name: "a.yml", size: 1, line: 3))
    }

    @Test func goToLineTextsAreTranslated() {
        for key in [
            "native.editor.goToLine.title", "native.editor.goToLine.label", "native.editor.goToLine.confirm",
            "native.editor.goToLine.invalid",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
