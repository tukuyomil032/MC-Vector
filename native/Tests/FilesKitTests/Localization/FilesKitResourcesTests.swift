// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite("FilesKit resources")
@MainActor
struct FilesKitResourcesTests {
    @Test func findsABundleWithAnyPackageName() throws {
        let resources = try TestDirectory.make("resources")
        let bundleURL = resources.appendingPathComponent("SamplePackage_FilesKit.bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        try TestDirectory.write(
            "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key>"
                + "<string>test.fileskit</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>",
            to: "Info.plist",
            in: bundleURL
        )

        var usedModuleBundle = false
        let bundle = FilesKitResources.resolve(mainResourceURL: resources) {
            usedModuleBundle = true
            return .main
        }

        #expect(bundle.bundleURL.standardizedFileURL == bundleURL.standardizedFileURL)
        #expect(!usedModuleBundle)
    }

    @Test func fallsBackToTheModuleBundleWhenNoPackageBundleExists() throws {
        let resources = try TestDirectory.make("resources")

        var usedModuleBundle = false
        let bundle = FilesKitResources.resolve(mainResourceURL: resources) {
            usedModuleBundle = true
            return .main
        }

        #expect(bundle.bundleURL.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL)
        #expect(usedModuleBundle)
    }
}
