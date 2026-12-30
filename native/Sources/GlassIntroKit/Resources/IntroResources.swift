// SPDX-License-Identifier: GPL-3.0-or-later
//
// Added by MC-Vector; not part of the original GlassIntroKit (see NOTICE).

import Foundation
import SwiftUI

/// Where this module's strings and shader library are. MC-Vector ships the bundle in
/// Contents/Resources; `Bundle.module` stops the app when it finds none, so it only
/// serves tests and `swift run`.
enum IntroResources {
    static let bundle: Bundle = {
        if let resources = Bundle.main.resourceURL,
            let bundle = Bundle(url: resources.appendingPathComponent("MCVector_GlassIntroKit.bundle"))
        {
            return bundle
        }
        return Bundle.module
    }()
}

/// The welcome's Metal scene. `swift build` does not compile `.metal` files, so the library
/// is made beforehand by scripts/build-shaders.sh. Compiling on the device is no way out:
/// only a dynamic library can be saved there, and Metal aborts the app when SwiftUI takes
/// a stitchable function out of one (seen on macOS 27.2).
enum IntroShader {
    static let library: ShaderLibrary = {
        guard let url = IntroResources.bundle.url(forResource: "WelcomeScene", withExtension: "metallib") else {
            return .bundle(IntroResources.bundle)
        }
        return ShaderLibrary(url: url)
    }()
}
