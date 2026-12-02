// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

/// Column view's moves (the FilesModel extension in FilesColumnView.swift),
/// against the real core.
@Suite("FilesColumnView", .serialized)
@MainActor
struct FilesColumnViewTests {
    private func open() async throws -> (FilesModel, [String]) {
        let (url, relative) = try TestCore.workspace("columns")
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("inner/deeper"), withIntermediateDirectories: true)
        try TestDirectory.write("x\n", to: "file.txt", in: url)
        try TestDirectory.write("y\n", to: "inner/nested.txt", in: url)
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [relative])
        await model.reload()
        return (model, [relative])
    }

    @Test func choosingAFolderOpensItToTheRight() async throws {
        let (model, path) = try await open()
        model.chooseInColumn(Fixtures.row("inner", directory: true), in: path, isCurrent: true)
        #expect(model.path == path + ["inner"])
    }

    @Test func choosingAFileInTheCurrentColumnSelectsIt() async throws {
        let (model, path) = try await open()
        model.chooseInColumn(Fixtures.row("file.txt"), in: path, isCurrent: true)
        #expect(model.selection == ["file.txt"])
        #expect(model.path == path)
    }

    @Test func choosingAFileInAnEarlierColumnGoesBackToIt() async throws {
        let (model, path) = try await open()
        model.navigate(to: path + ["inner"])
        model.chooseInColumn(Fixtures.row("file.txt"), in: path, isCurrent: false)
        #expect(model.path == path)
        #expect(model.selection == ["file.txt"])
        #expect(model.selectionAnchor == "file.txt")
    }

    @Test func leftGoesUpWithTheFolderJustLeftSelected() async throws {
        let (model, path) = try await open()
        model.navigate(to: path + ["inner"])
        #expect(model.columnLeft())
        #expect(model.path == path)
        #expect(model.selection == ["inner"])
    }

    @Test func leftAtTheRootDoesNothing() {
        let model = FilesModel(serverID: TestCore.serverID)
        #expect(!model.columnLeft())
    }

    @Test func rightOpensTheOneSelectedFolder() async throws {
        let (model, path) = try await open()
        model.selection = ["inner"]
        #expect(model.columnRight())
        #expect(model.path == path + ["inner"])
    }

    @Test func rightOnAFileOrSeveralEntriesDoesNothing() async throws {
        let (model, path) = try await open()
        model.selection = ["file.txt"]
        #expect(!model.columnRight())
        model.selection = ["inner", "file.txt"]
        #expect(!model.columnRight())
        model.selection = []
        #expect(!model.columnRight())
        #expect(model.path == path)
    }

    @Test func thePreviewIsTheOneSelectedFile() async throws {
        let (model, _) = try await open()
        model.selection = ["file.txt"]
        #expect(model.columnPreviewRow?.name == "file.txt")
        model.selection = ["inner"]
        #expect(model.columnPreviewRow == nil)
        model.selection = ["file.txt", "inner"]
        #expect(model.columnPreviewRow == nil)
    }
}
