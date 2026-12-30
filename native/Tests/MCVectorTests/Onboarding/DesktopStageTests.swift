// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// The stage that dims every screen. The windows themselves are checked by ONBOARDING-stage-hide:
/// a unit test must not cover the desktop.
@Suite("Desktop stage")
struct DesktopStageTests {
    @Test func theViewGoesOnTheWantedScreen() {
        #expect(DesktopStage.stageIndex(screenIDs: [1, 7, 3], wanted: 7) == 1)
    }

    @Test func theViewMovesToTheFirstScreenWhenItsOwnWasUnplugged() {
        #expect(DesktopStage.stageIndex(screenIDs: [1, 3], wanted: 7) == 0)
    }

    @Test func theFirstScreenServesWhenNoneIsWanted() {
        #expect(DesktopStage.stageIndex(screenIDs: [nil, 3], wanted: nil) == 0)
    }

    @Test func aScreenWithoutAnIDIsNeverTakenForTheWantedOne() {
        #expect(DesktopStage.stageIndex(screenIDs: [nil, 3], wanted: 3) == 1)
    }

    @Test @MainActor func dismissingAnUnshownStageDoesNothing() {
        let stage = DesktopStage()
        stage.dismiss()
        #expect(!stage.isPresented)
        #expect(stage.stageWindow == nil)
    }
}
