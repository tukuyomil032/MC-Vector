// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassTextFieldTests {
    @Test func initializerPreservesTitleAndCallback() {
        var calls = 0
        let field = GlassTextField("Name", text: .constant("value")) { calls += 1 }
        #expect(field.title == "Name")
        #expect(calls == 0)
        field.onSubmit()
        field.onSubmit()
        #expect(calls == 2)
    }
    @Test func emptyTitleAndDefaultCallback() {
        let field = GlassTextField("", text: .constant(""))
        #expect(field.title.isEmpty)
        field.onSubmit()
    }
}
