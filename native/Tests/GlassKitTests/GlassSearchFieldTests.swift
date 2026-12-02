// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassSearchFieldTests {
    @Test func initializerPreservesLabelsAndCallback() {
        var calls = 0
        let field = GlassSearchField(text: .constant("query"), prompt: "Search", clearLabel: "Clear") { calls += 1 }
        #expect(field.prompt == "Search")
        #expect(field.clearLabel == "Clear")
        #expect(calls == 0)
        field.onSubmit()
        #expect(calls == 1)
    }
    @Test func emptyLabelsAndDefaultCallback() {
        let field = GlassSearchField(text: .constant(""), prompt: "", clearLabel: "")
        #expect(field.prompt.isEmpty)
        #expect(field.clearLabel.isEmpty)
        field.onSubmit()
    }
}
