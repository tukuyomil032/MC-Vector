// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassGroupTests {
    @Test func defaultSpacingAndBuilder() {
        let group = GlassGroup { Text("Group") }
        #expect(group.spacing == 6)
        #expect(group.content == Text("Group"))
    }
    @Test(arguments: [CGFloat(-1), 0, 20])
    func explicitSpacingIsPreserved(spacing: CGFloat) {
        let group = GlassGroup(spacing: spacing) { EmptyView() }
        #expect(group.spacing == spacing)
    }
}
