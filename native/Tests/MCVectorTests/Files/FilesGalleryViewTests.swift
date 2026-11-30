// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@Suite("FilesGalleryView")
struct FilesGalleryViewTests {
    @Test func theStageFollowsTheShorterSide() {
        #expect(FilesGalleryView.stageSide(CGSize(width: 800, height: 300)) == 252)
        #expect(FilesGalleryView.stageSide(CGSize(width: 300, height: 800)) == 252)
    }

    @Test func theStageStaysBetween64And512() {
        #expect(FilesGalleryView.stageSide(CGSize(width: 2000, height: 1500)) == 512)
        #expect(FilesGalleryView.stageSide(CGSize(width: 90, height: 90)) == 64)
        #expect(FilesGalleryView.stageSide(.zero) == 64)
    }

    @Test func rightClickingASelectedEntryActsOnTheSelection() {
        #expect(FilesContextMenu.names(for: "a", selection: ["a", "b"]) == ["a", "b"])
    }

    @Test func rightClickingAnotherEntryActsOnItAlone() {
        #expect(FilesContextMenu.names(for: "c", selection: ["a", "b"]) == ["c"])
        #expect(FilesContextMenu.names(for: "c", selection: []) == ["c"])
    }
}
