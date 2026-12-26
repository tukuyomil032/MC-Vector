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

        @Test func onlyPlainScreenshotsIgnoreTheMouse() {
            #expect(BackgroundRun.ignoresMouse(["MCVector", "--capture-state", "FILES-root"]))
            for id in ["VERIFY-clicks", "E2E-navigate", "MOTION-tearoff", "PLAYGROUND-finderToolbar"] {
                #expect(!BackgroundRun.ignoresMouse(["MCVector", "--capture-state", id]), "\(id)")
            }
            #expect(!BackgroundRun.ignoresMouse(["MCVector"]))
            #expect(!BackgroundRun.ignoresMouse(["MCVector", "--capture-state"]))
        }
    }
#endif
