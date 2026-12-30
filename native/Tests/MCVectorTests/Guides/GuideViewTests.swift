// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("GuideView")
@MainActor
struct GuideViewTests {
    @Test func theNgrokRouteShowsItsGuide() {
        #expect(NgrokGuideView.guide == Guide.ngrok)
    }

    @Test func theCodeBlockAndBackTextsAreTranslated() {
        for key in ["common.back", "arcUi.codeBlock.copyCode", "arcUi.copy.copied"] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
