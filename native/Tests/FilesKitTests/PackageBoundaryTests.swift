// SPDX-License-Identifier: MIT

import Foundation
import Testing

/// FilesKit is going to be a package of its own.
@Suite struct PackageBoundaryTests {
    private static func files(in folder: String) -> [URL] {
        let root = TestDirectory.package.appendingPathComponent(folder)
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        return (walker?.compactMap { $0 as? URL } ?? []).filter { $0.pathExtension == "swift" }
    }

    @Test(arguments: ["Sources/FilesKit", "Tests/FilesKitTests"])
    func onlySystemFrameworksAndGlassKitAreImported(_ folder: String) throws {
        let allowed: Set = [
            "AppKit", "Darwin", "Dispatch", "FilesKit", "Foundation", "GlassKit", "Observation", "Quartz",
            "QuickLookThumbnailing", "SwiftUI", "Synchronization", "Testing", "UniformTypeIdentifiers",
        ]
        let files = Self.files(in: folder)
        #expect(files.count > 5)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.hasPrefix("// SPDX-License-Identifier: MIT\n"), "\(file.lastPathComponent)")
            for line in text.split(separator: "\n")
            where line.hasPrefix("import ") || line.hasPrefix("@testable import ") {
                let module = String(line.split(separator: " ").last ?? "")
                #expect(allowed.contains(module), "\(file.lastPathComponent) imports \(module)")
            }
        }
    }
}
