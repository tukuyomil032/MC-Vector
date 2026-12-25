// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@MainActor
@Suite struct FilesConfigurationTests {
    @Test func onlyAnIDAndATitleAreNeeded() {
        let configuration = FilesConfiguration(rootID: "one", rootTitle: { "Project" })
        #expect(configuration.rootTitle() == "Project")
        #expect(configuration.rootName == nil)
        #expect(configuration.preferences.prefix == "files.")
        #expect(configuration.extraKinds.isEmpty)
        #expect(configuration.onOpenFile == nil)
        #expect(FilesConfiguration.supportedLanguages.contains(configuration.language()))
    }

    @Test func theTitleFollowsARename() {
        var name = "Before"
        let configuration = FilesConfiguration(rootID: "one", rootTitle: { name })
        name = "After"
        #expect(configuration.rootTitle() == "After")
    }
}
