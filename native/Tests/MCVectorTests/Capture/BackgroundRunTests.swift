// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Testing

    @testable import MCVector

    @Suite struct BackgroundRunTests {
        @Test func onlyTheScriptsValueAsksForIt() {
            #expect(BackgroundRun.isRequested(["MCVECTOR_BACKGROUND": "1"]))
            #expect(!BackgroundRun.isRequested(["MCVECTOR_BACKGROUND": "0"]))
            #expect(!BackgroundRun.isRequested([:]))
        }
    }
#endif
