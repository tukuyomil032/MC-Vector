// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

/// The licence notices shipped with the app name every Swift package it is built with,
/// in the version that native/Package.resolved pins.
@Suite("Third-party notices")
struct ThirdPartyNoticesTests {
    private struct Resolved: Decodable {
        struct Pin: Decodable {
            struct State: Decodable {
                let version: String?
                let revision: String
            }
            let identity: String
            let state: State
        }
        let pins: [Pin]
    }

    @Test func everyPinnedPackageIsNamedInItsVersion() throws {
        let native = TestDirectory.nativeDirectory
        let resolved = try JSONDecoder().decode(
            Resolved.self, from: Data(contentsOf: native.appendingPathComponent("Package.resolved")))
        let notices = try String(
            contentsOf: native.appendingPathComponent("Resources/ThirdPartyNotices.txt"), encoding: .utf8)
        let headings = Set(notices.split(separator: "\n").map { $0.lowercased() })
        #expect(resolved.pins.count > 10)
        for pin in resolved.pins {
            let heading = "\(pin.identity) \(pin.state.version ?? String(pin.state.revision.prefix(12)))"
            #expect(headings.contains(heading), "ThirdPartyNotices.txt has no heading \"\(heading)\"")
        }
    }
}
