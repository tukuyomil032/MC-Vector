// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("Tour pages")
struct TourPagesTests {
    @Test("Only the models' page depends on an AI")
    func shown() {
        #expect(TourPage.shown(hasAI: true) == TourPage.allCases)
        #expect(Set(TourPage.allCases).subtracting(TourPage.shown(hasAI: false)) == [.models])
    }

    @Test("Every page with a recording has it in both languages")
    func recordings() {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Resources/Tour").standardized
        for page in TourPage.allCases where page.exhibit == .film(page) {
            for language in ["ja", "en"] {
                let file = folder.appending(path: "\(page.rawValue)-\(language).mp4").path
                #expect(FileManager.default.fileExists(atPath: file), "\(file)")
            }
        }
    }

    @Test("A page's loop comes in the app's language, or else in English")
    func video() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tour-\(UUID().uuidString).bundle")
        let folder = root.appending(path: "Contents/Resources/Tour")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["plugins-ja.mp4", "plugins-en.mp4"] { try Data().write(to: folder.appending(path: name)) }
        let bundle = try #require(Bundle(url: root))
        #expect(TourPage.plugins.video(language: "ja", in: bundle)?.lastPathComponent == "plugins-ja.mp4")
        #expect(TourPage.plugins.video(language: "fr", in: bundle)?.lastPathComponent == "plugins-en.mp4")
    }

    @Test("Every page has its words in both languages")
    func words() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Resources/native-strings.json").standardized
        let strings = try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: url))
        let keys = TourPage.allCases.flatMap { [$0.titleKey, $0.textKey] } + ["onboarding.tour.ready.textWithServers"]
        for key in keys {
            #expect(strings[key]?["ja"]?.isEmpty == false && strings[key]?["en"]?.isEmpty == false, "\(key)")
        }
    }
}
