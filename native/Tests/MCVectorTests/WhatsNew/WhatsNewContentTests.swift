// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("What's new: content")
struct WhatsNewContentTests {
    private func words(_ name: String) -> String {
        #"{"title":"\#(name)","text":"\#(name) text","video":{"url":"https://example.com/\#(name).mp4","size":3,"sha256":"ab"}}"#
    }

    private func file(_ releases: String...) -> Data {
        Data(#"{"releases":[\#(releases.joined(separator: ","))]}"#.utf8)
    }

    @Test("Gives the words and the film of the app's language; English for any other")
    func languages() throws {
        let data = file(#"{"version":"0.0.2","features":[{"id":"files","en":\#(words("en")),"ja":\#(words("ja"))}]}"#)
        let release = try #require(try WhatsNewContent.releases(from: data).first)
        let feature = try #require(release.features.first)
        #expect(feature.words(language: "ja").title == "ja")
        #expect(feature.words(language: "ja").video.url.lastPathComponent == "ja.mp4")
        #expect(feature.words(language: "en").title == "en")
        #expect(feature.words(language: "fr").title == "en")
        #expect(release.changes?.lastPathComponent == "native-v0.0.2")
    }

    @Test("A version without features counts as not described")
    func empty() throws {
        #expect(try WhatsNewContent.releases(from: file(#"{"version":"0.0.2","features":[]}"#)).isEmpty)
    }

    @Test("A missing language, an unreadable version and a broken file are errors")
    func broken() {
        let half = file(#"{"version":"0.0.2","features":[{"id":"files","en":\#(words("en"))}]}"#)
        #expect(throws: DecodingError.self) { try WhatsNewContent.releases(from: half) }
        let odd = file(#"{"version":"next","features":[]}"#)
        #expect(throws: DecodingError.self) { try WhatsNewContent.releases(from: odd) }
        #expect(throws: (any Error).self) { try WhatsNewContent.releases(from: Data("{".utf8)) }
    }

    @Test("The file the app ships can be read")
    func shipped() throws {
        let file = TestDirectory.nativeDirectory.appending(path: "Resources/whats-new.json")
        _ = try WhatsNewContent.releases(from: Data(contentsOf: file))
    }

    @Test("Version 1.0.0 presents its six features in both languages, each with its own film")
    func firstStableVersion() throws {
        let file = TestDirectory.nativeDirectory.appending(path: "Resources/whats-new.json")
        let releases = try WhatsNewContent.releases(from: Data(contentsOf: file))
        let release = try #require(releases.first { $0.version == AppVersion("1.0.0") })
        #expect(
            release.features.map(\.id)
                == ["assistant", "apple-intelligence", "files", "editor", "liquid-glass", "toolbar"])
        for feature in release.features {
            for language in ["en", "ja"] {
                let words = feature.words(language: language)
                #expect(!words.title.isEmpty && !words.text.isEmpty)
                #expect(words.video.url.lastPathComponent == "\(feature.id)-\(language).mp4")
            }
        }
    }

    @Test("Without the file there is nothing to show")
    func missing() throws {
        let folder = try TestDirectory.make("no-whats-new")
        let bundle = try #require(Bundle(url: folder))
        #expect(WhatsNewContent.bundled(in: bundle).isEmpty)
    }
}
