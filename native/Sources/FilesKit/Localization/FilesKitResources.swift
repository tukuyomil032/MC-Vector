// SPDX-License-Identifier: MIT

import Foundation

@MainActor
enum FilesKitResources {
    static let bundle = resolve(mainResourceURL: Bundle.main.resourceURL) { Bundle.module }

    static func resolve(mainResourceURL: URL?, moduleBundle: () -> Bundle) -> Bundle {
        guard let mainResourceURL,
            let candidates = try? FileManager.default.contentsOfDirectory(
                at: mainResourceURL,
                includingPropertiesForKeys: nil
            )
        else {
            return moduleBundle()
        }

        let suffix = "_FilesKit.bundle"
        let matchingBundles = candidates.filter {
            let name = $0.lastPathComponent
            return name.hasSuffix(suffix) && name.count > suffix.count
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }

        for url in matchingBundles {
            if let bundle = Bundle(url: url) { return bundle }
        }
        return moduleBundle()
    }
}
