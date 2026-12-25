// SPDX-License-Identifier: MIT

import Testing

@testable import FilesKit

@Suite struct FilesErrorTests {
    @Test func theDescriptionPrefersTheMessageThenTheDetailThenTheCode() {
        #expect(FilesError(.failed, message: "Shown", detail: "logged").localizedDescription == "Shown")
        #expect(FilesError(.failed, detail: "logged").localizedDescription == "logged")
        #expect(FilesError(.notFound).localizedDescription == "notFound")
    }
}
