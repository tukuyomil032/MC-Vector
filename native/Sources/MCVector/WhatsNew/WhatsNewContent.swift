// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import OSLog

/// The new features of one version, in both languages. The recordings are not in the app.
struct WhatsNewRelease: Decodable, Equatable, Sendable {
    struct Clip: Decodable, Hashable, Sendable {
        let url: URL
        let size: Int
        let sha256: String
    }

    struct Words: Decodable, Equatable, Sendable {
        let title: String
        let text: String
        let video: Clip
    }

    struct Feature: Decodable, Equatable, Sendable {
        let id: String
        let en: Words
        let ja: Words

        func words(language: String) -> Words { language == "ja" ? ja : en }
    }

    let version: AppVersion
    let features: [Feature]

    init(version: AppVersion, features: [Feature]) {
        self.version = version
        self.features = features
    }

    private enum CodingKeys: CodingKey { case version, features }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let text = try values.decode(String.self, forKey: .version)
        guard let version = AppVersion(text) else {
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: values, debugDescription: "Not a version: \(text)")
        }
        self.version = version
        features = try values.decode([Feature].self, forKey: .features)
    }

    /// The version's page on GitHub, with everything that changed.
    var changes: URL? { URL(string: "https://github.com/tukuyomil032/MC-Vector/releases/tag/native-v\(version)") }
}

/// Resources/whats-new.json, written by scripts/whats-new-media.mjs.
enum WhatsNewContent {
    static let log = Logger(subsystem: "com.tukuyomi032.mcvector.native", category: "whats-new")

    private struct File: Decodable { let releases: [WhatsNewRelease] }

    static func releases(from data: Data) throws -> [WhatsNewRelease] {
        try JSONDecoder().decode(File.self, from: data).releases.filter { !$0.features.isEmpty }
    }

    /// Nothing when the file is missing or broken: the app starts all the same.
    static func bundled(in bundle: Bundle = .main) -> [WhatsNewRelease] {
        guard let url = bundle.url(forResource: "whats-new", withExtension: "json") else { return [] }
        do {
            return try releases(from: Data(contentsOf: url))
        } catch {
            log.error("whats-new.json cannot be read: \(error, privacy: .public)")
            return []
        }
    }
}
