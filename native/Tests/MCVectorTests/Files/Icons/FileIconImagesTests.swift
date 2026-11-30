// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

/// The colored icons: every name the catalog can answer has its SVG in
/// Resources/MaterialIcons, and each SVG is one NSImage can read.
@Suite("FileIconImages")
@MainActor
struct FileIconImagesTests {
    static let folder = TestDirectory.nativeDirectory.appendingPathComponent("Resources/MaterialIcons")

    static var catalogNames: Set<String> {
        Set(FileIconCatalog.minecraftFolders.values)
            .union(FileIconCatalog.folders.values)
            .union(FileIconCatalog.files.values)
            .union(FileIconCatalog.extensions.values)
            .union([FileIconCatalog.plainFolder, FileIconCatalog.plainFile])
    }

    @Test func everyCatalogIconHasItsSVG() {
        let missing = Self.catalogNames.filter {
            !FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent("\($0).svg").path)
        }
        #expect(missing.isEmpty, "missing SVGs: \(missing.sorted())")
    }

    @Test func everySVGIsReadable() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "svg" }
        #expect(!files.isEmpty)
        for file in files {
            #expect(NSImage(contentsOf: file) != nil, "\(file.lastPathComponent)")
        }
    }

    @Test func aMissingIconIsNilEveryTime() {
        // The test bundle has no icons: the miss is remembered, not retried as an error.
        #expect(FileIconImages.image(named: "no-such-icon") == nil)
        #expect(FileIconImages.image(named: "no-such-icon") == nil)
    }
}
