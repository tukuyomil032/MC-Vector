// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation

/// Checks pasteboard access without reading or changing the user's general pasteboard.
enum TestPasteboard {
    static let isAvailable: Bool = {
        let pasteboard = NSPasteboard(name: .init(rawValue: "com.mcvector.tests.\(UUID().uuidString)"))
        defer {
            pasteboard.clearContents()
            pasteboard.releaseGlobally()
        }

        let text = "mcvector-pasteboard-capability-\(UUID().uuidString)"
        let writesString = pasteboard.setString(text, forType: .string)
        let readsString = pasteboard.string(forType: .string) == text

        pasteboard.clearContents()
        let url = URL(fileURLWithPath: "/private/tmp/mcvector-pasteboard-capability")
        let writesFileURL = pasteboard.writeObjects([url as NSURL])
        let fileURLs =
            pasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []
        let readsFileURL = fileURLs.contains { ($0 as URL).standardizedFileURL == url.standardizedFileURL }

        return writesString && readsString && writesFileURL && readsFileURL
    }()
}
