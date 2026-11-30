// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("FilesShare")
@MainActor
struct FilesShareTests {
    @Test func fileURLsAreSortedAndResolveInsideTheCurrentFolder() throws {
        let workspace = try TestCore.workspace("share")
        let first = try TestDirectory.write("a", to: "a.txt", in: workspace.url)
        let last = try TestDirectory.write("z", to: "z.txt", in: workspace.url)
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [workspace.relative])
        #expect(model.fileURLs(["z.txt", "a.txt"]) == [first, last])
        #expect(model.fileURLs([]).isEmpty)
    }

    @Test func safeMissingEntriesResolveWhileEscapingEntriesAreOmitted() throws {
        let workspace = try TestCore.workspace("share-invalid")
        let valid = try TestDirectory.write("ok", to: "valid.txt", in: workspace.url)
        let missing = workspace.url.appendingPathComponent("missing.txt")
        let outside = try TestDirectory.make("share-outside")
        try FileManager.default.createSymbolicLink(
            at: workspace.url.appendingPathComponent("link"), withDestinationURL: outside)
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [workspace.relative])
        #expect(model.fileURLs(["valid.txt", "missing.txt", "../../escape", "link"]) == [missing, valid])
        #expect(FilesModel(serverID: "missing-share").fileURLs(["valid.txt"]).isEmpty)
    }
}
