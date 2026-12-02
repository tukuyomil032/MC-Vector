// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("InlineErrorBanner")
struct InlineErrorBannerTests {
    @Test func aMessageShowsUnderTheTitle() {
        #expect(InlineErrorBanner.detail("Port 25565 is in use") == "Port 25565 is in use")
    }

    @Test func noOrAnEmptyMessageShowsTheTitleAlone() {
        #expect(InlineErrorBanner.detail(nil) == nil)
        #expect(InlineErrorBanner.detail("") == nil)
    }
}
