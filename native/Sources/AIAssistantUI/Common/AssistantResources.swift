// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
//
// Where this module's resources (provider icons, Genie.metal) are. SwiftPM's generated
// `Bundle.module` only looks at the .app's root and at the build machine's build folder, and
// stops the app when both miss. MC-Vector ships the bundle in Contents/Resources (the .app
// root must stay empty for code signing), so look there first and only fall back to
// `Bundle.module` outside an app bundle (tests, `swift run`).

import Foundation

enum AssistantResources {
    static let bundleName = "MCVector_AIAssistantUI.bundle"

    static let bundle: Bundle = {
        if let resources = Bundle.main.resourceURL,
            let bundle = Bundle(url: resources.appendingPathComponent(bundleName))
        {
            return bundle
        }
        return Bundle.module
    }()
}
