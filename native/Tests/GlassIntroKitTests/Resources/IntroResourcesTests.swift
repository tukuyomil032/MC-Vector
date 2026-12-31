// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation
import Metal
import Testing

@testable import GlassIntroKit

@Suite("Intro resources")
struct IntroResourcesTests {
    private static let shaders = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("../../../Sources/GlassIntroKit/Shaders").standardizedFileURL

    @Test("The shipped shader library was made from the current source")
    func libraryMatchesSource() throws {
        let source = try Data(contentsOf: Self.shaders.appendingPathComponent("WelcomeScene.metal"))
        let recorded = try String(
            contentsOf: Self.shaders.appendingPathComponent("WelcomeScene.metal.sha256"), encoding: .utf8)
        let hash = SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined()
        #expect(
            hash == recorded.trimmingCharacters(in: .whitespacesAndNewlines),
            "WelcomeScene.metal changed: run native/scripts/build-shaders.sh")
    }

    /// Metal aborts the process on a library whose functions SwiftUI cannot use.
    @Test("The scene's function can be taken out of the shipped library")
    func sceneFunctionLoads() throws {
        let url = try #require(IntroResources.bundle.url(forResource: "WelcomeScene", withExtension: "metallib"))
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(URL: url)
        #expect(library.type == .executable)
        #expect(library.makeFunction(name: "welcomeScene") != nil)
    }
}
