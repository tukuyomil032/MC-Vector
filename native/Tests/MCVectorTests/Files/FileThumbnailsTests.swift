// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("FileThumbnails")
@MainActor
struct FileThumbnailsTests {
    @Test func keyIncludesServerPathSecondAndPointSize() {
        let date = Date(timeIntervalSince1970: 1234.75)
        #expect(
            FileThumbnails.key(serverID: "s", relative: "a/b.png", modified: date, size: 128.9) == "s/a/b.png@1234x128")
        #expect(
            FileThumbnails.key(serverID: "s", relative: "a/b.png", modified: date.addingTimeInterval(1), size: 128)
                != FileThumbnails.key(serverID: "s", relative: "a/b.png", modified: date, size: 128))
    }

    @Test func distinctInputsDoNotReuseAnOrdinaryKey() {
        let date = Date(timeIntervalSince1970: 100)
        let keys = [
            FileThumbnails.key(serverID: "s", relative: "a", modified: date, size: 64),
            FileThumbnails.key(serverID: "t", relative: "a", modified: date, size: 64),
            FileThumbnails.key(serverID: "s", relative: "b", modified: date, size: 64),
            FileThumbnails.key(serverID: "s", relative: "a", modified: date, size: 128),
        ]
        #expect(Set(keys).count == keys.count)
    }

    @Test func unresolvedFileDoesNotPopulateEitherCache() async {
        let key = UUID().uuidString
        #expect(FileThumbnails.cached(key) == nil)
        #expect(!FileThumbnails.hasNone(key))
        let image = await FileThumbnails.load(
            serverID: "missing-\(key)", relative: "none.png", key: key, size: 64, scale: 1)
        #expect(image == nil)
        #expect(FileThumbnails.cached(key) == nil)
        #expect(!FileThumbnails.hasNone(key))
    }
}
