// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import MCVector

/// Answers instead of the network, by the address asked for.
final class WhatsNewStub: URLProtocol, @unchecked Sendable {
    enum Answer: Sendable {
        case data(Data)
        case status(Int)
        case failure(URLError.Code)
    }

    private static let answers = Mutex<[URL: Answer]>([:])
    private static let asked = Mutex<[URL: Int]>([:])

    static func answer(_ url: URL, with answer: Answer) { answers.withLock { $0[url] = answer } }
    static func requests(for url: URL) -> Int { asked.withLock { $0[url] ?? 0 } }

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WhatsNewStub.self]
        return WhatsNewMedia.makeSession(configuration)
    }

    /// A release with these films; the stub answers with them until told otherwise.
    static func release(_ version: String = "0.0.2", films: [String]) throws -> WhatsNewRelease {
        let features = try films.map { film in
            let url = try #require(URL(string: "https://films.invalid/\(UUID().uuidString)/\(film).mp4"))
            let data = Data(film.utf8)
            answer(url, with: .data(data))
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let clip = WhatsNewRelease.Clip(url: url, size: data.count, sha256: hash)
            let words = WhatsNewRelease.Words(title: film, text: film, video: clip)
            return WhatsNewRelease.Feature(id: film, en: words, ja: words)
        }
        return WhatsNewRelease(version: try #require(AppVersion(version)), features: features)
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        Self.asked.withLock { $0[url, default: 0] += 1 }
        let answer = Self.answers.withLock { $0[url] } ?? .status(404)
        let respond = { [self] (status: Int, data: Data) in
            if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        switch answer {
        case .data(let data): respond(200, data)
        case .status(let status): respond(status, Data("no".utf8))
        case .failure(let code): client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }
}

@Suite("What's new: media")
struct WhatsNewMediaTests {
    private func media() throws -> WhatsNewMedia {
        WhatsNewMedia(root: try TestDirectory.make("whats-new"), session: WhatsNewStub.session)
    }

    private func url(_ release: WhatsNewRelease, _ index: Int) -> URL { release.features[index].en.video.url }

    private func files(_ media: WhatsNewMedia, _ release: WhatsNewRelease) -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: media.folder(of: release.version).path))?.count ?? 0
    }

    @Test("Every film is on this Mac before anything is shown, in the order of the features")
    func downloads() async throws {
        let media = try media()
        let release = try WhatsNewStub.release(films: ["one", "two", "three"])
        let items = try await media.items(of: release, language: "ja")
        #expect(items.map(\.title) == ["one", "two", "three"])
        for item in items { #expect(try Data(contentsOf: item.video) == Data(item.title.utf8)) }
    }

    @Test("Films that are there already are not downloaded again; a damaged one is")
    func reuses() async throws {
        let media = try media()
        let release = try WhatsNewStub.release(films: ["one", "two"])
        let items = try await media.items(of: release, language: "en")
        try Data("???".utf8).write(to: items[1].video)
        _ = try await media.items(of: release, language: "en")
        #expect(WhatsNewStub.requests(for: url(release, 0)) == 1)
        #expect(WhatsNewStub.requests(for: url(release, 1)) == 2)
        #expect(try Data(contentsOf: items[1].video) == Data("two".utf8))
    }

    @Test("A film that is cut off, or another one of the same size, is not kept")
    func mismatches() async throws {
        for wrong in ["on", "eno"] {
            let media = try media()
            let release = try WhatsNewStub.release(films: ["one"])
            WhatsNewStub.answer(url(release, 0), with: .data(Data(wrong.utf8)))
            await #expect(throws: WhatsNewMedia.Failure.mismatch) {
                try await media.items(of: release, language: "en")
            }
            #expect(files(media, release) == 0)
        }
    }

    @Test("A missing film and a dead connection are errors, and the next try succeeds")
    func failures() async throws {
        let media = try media()
        let release = try WhatsNewStub.release(films: ["one"])
        WhatsNewStub.answer(url(release, 0), with: .status(404))
        await #expect(throws: WhatsNewMedia.Failure.status(404)) {
            try await media.items(of: release, language: "en")
        }
        WhatsNewStub.answer(url(release, 0), with: .failure(.timedOut))
        await #expect(throws: URLError.self) { try await media.items(of: release, language: "en") }
        WhatsNewStub.answer(url(release, 0), with: .data(Data("one".utf8)))
        #expect(try await media.items(of: release, language: "en").count == 1)
    }

    @Test("Leftovers of other versions go, and everything goes in the end")
    func cleansUp() async throws {
        let media = try media()
        let old = try WhatsNewStub.release("0.0.2", films: ["one"])
        let new = try WhatsNewStub.release("0.0.3", films: ["two"])
        _ = try await media.items(of: old, language: "en")
        _ = try await media.items(of: new, language: "en")
        media.removeAll(except: new.version)
        #expect(files(media, old) == 0)
        #expect(files(media, new) == 1)
        media.removeAll()
        #expect(!FileManager.default.fileExists(atPath: media.root.path))
    }
}
