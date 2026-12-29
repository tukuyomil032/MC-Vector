// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

/// The app's buttons are glass (`glassButtonStyle`). This finds the system's bordered
/// styles in the sources, so that a new screen does not bring them back.
@Suite("Button styles in the sources")
struct ButtonStyleSourceTests {
    @Test func noScreenUsesTheBorderedStyles() throws {
        let sources = TestDirectory.nativeDirectory.appendingPathComponent("Sources/MCVector")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var read = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            // The Playground shows the system's look beside others on purpose.
            guard !file.pathComponents.contains("Playground") else { continue }
            read += 1
            let text = try String(contentsOf: file, encoding: .utf8)
            for style in [".buttonStyle(.bordered)", ".buttonStyle(.borderedProminent)"] {
                #expect(!text.contains(style), "\(file.lastPathComponent) uses \(style)")
            }
        }
        #expect(read > 100)
    }
}
