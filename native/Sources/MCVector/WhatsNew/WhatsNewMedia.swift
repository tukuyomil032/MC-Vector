// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation

/// The recordings of the new features: downloaded when they are about to be shown, and deleted
/// once they were seen, so that they never add to the app's size.
struct WhatsNewMedia: Sendable {
    enum Failure: Error, Equatable {
        case status(Int)
        /// Cut off, or not the file whats-new.json describes.
        case mismatch
    }

    /// One folder per version.
    let root: URL
    let session: URLSession

    init(root: URL = Self.cacheFolder, session: URLSession = Self.makeSession()) {
        self.root = root
        self.session = session
    }

    static var cacheFolder: URL {
        URL.cachesDirectory.appending(path: "com.tukuyomi032.mcvector.native/whats-new", directoryHint: .isDirectory)
    }

    static func makeSession(_ configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }

    func folder(of version: AppVersion) -> URL {
        root.appending(path: version.description, directoryHint: .isDirectory)
    }

    /// The features with their recordings on this Mac. Throws unless every one of them is there;
    /// the ones that did arrive are kept for the next try.
    func items(of release: WhatsNewRelease, language: String) async throws -> [WhatsNewItem] {
        let folder = folder(of: release.version)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let words = release.features.map { $0.words(language: language) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for clip in Set(words.map(\.video)) {
                group.addTask { try await fetch(clip, into: folder) }
            }
            try await group.waitForAll()
        }
        return zip(release.features, words).map { feature, words in
            WhatsNewItem(
                id: feature.id, title: words.title, text: words.text, video: Self.file(of: words.video, in: folder))
        }
    }

    /// Deletes what is left of other versions, or everything.
    func removeAll(except version: AppVersion? = nil) {
        let files = FileManager.default
        guard let version else {
            try? files.removeItem(at: root)
            return
        }
        for folder in (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        where folder.lastPathComponent != version.description {
            try? files.removeItem(at: folder)
        }
    }

    /// Named after its content, so that a changed recording is never taken for the old one.
    private static func file(of clip: WhatsNewRelease.Clip, in folder: URL) -> URL {
        folder.appending(path: "\(clip.sha256).mp4")
    }

    private func fetch(_ clip: WhatsNewRelease.Clip, into folder: URL) async throws {
        let file = Self.file(of: clip, in: folder)
        if Self.matches(file, clip) { return }
        // URLSession writes to a file of its own: only a complete and checked one gets the name.
        let (download, response) = try await session.download(from: clip.url)
        defer { try? FileManager.default.removeItem(at: download) }
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 { throw Failure.status(status) }
        guard Self.matches(download, clip) else { throw Failure.mismatch }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: download, to: file)
    }

    private static func matches(_ file: URL, _ clip: WhatsNewRelease.Clip) -> Bool {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size == clip.size,
            let data = try? Data(contentsOf: file, options: .mappedIfSafe)
        else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == clip.sha256
    }
}
