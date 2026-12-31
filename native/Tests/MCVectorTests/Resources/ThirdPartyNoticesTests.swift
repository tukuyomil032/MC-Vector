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

    /// Copied into the sources, so Package.resolved does not know it.
    @Test func theTourKitCopyIsNamedWithItsLicence() throws {
        let native = TestDirectory.nativeDirectory
        let notices = try String(
            contentsOf: native.appendingPathComponent("Resources/ThirdPartyNotices.txt"), encoding: .utf8)
        let section = try #require(notices.range(of: "TourKit 1.0.0 (modified)\nLicense: MIT"))
        let rest = notices[section.upperBound...]
        #expect(rest.contains("Copyright (c) 2026 Ram Patra\n\nPermission is hereby granted"))
        for file in ["WhatsNewCard.swift", "WhatsNewWindow.swift"] {
            let source = try String(
                contentsOf: native.appendingPathComponent("Sources/MCVector/WhatsNew/\(file)"), encoding: .utf8)
            #expect(source.contains("Copyright (c) 2026 Ram Patra, MIT License"))
        }
    }

    /// Copied into the sources, so Package.resolved does not know it.
    @Test func theGlassIntroKitCopyIsNamedWithItsNoticeAndLicence() throws {
        let native = TestDirectory.nativeDirectory
        let notices = try String(
            contentsOf: native.appendingPathComponent("Resources/ThirdPartyNotices.txt"), encoding: .utf8)
        let section = try #require(notices.range(of: "GlassIntroKit 0.2.0 (modified)"))
        let rest = notices[section.upperBound...]
        #expect(rest.contains("Copyright (c) 2026 Jiaxu Li"))
        #expect(rest.contains("The \"hello\" handwriting stroke."))
        #expect(rest.contains("TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION"))
        #expect(rest.contains("END OF TERMS AND CONDITIONS"))

        let copy = native.appendingPathComponent("Sources/GlassIntroKit")
        for file in ["LICENSE", "NOTICE"] {
            #expect(FileManager.default.fileExists(atPath: copy.appendingPathComponent(file).path))
        }
    }
}
