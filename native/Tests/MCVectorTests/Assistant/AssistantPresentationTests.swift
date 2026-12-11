// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@MainActor
struct AssistantPresentationTests {
    private func presentation(default placement: AssistantPlacement) -> AssistantPresentation {
        let defaults = UserDefaults(suiteName: "AssistantPresentationTests-\(UUID().uuidString)")!
        let presentation = AssistantPresentation(defaults: defaults)
        presentation.defaultPlacement = placement
        return presentation
    }

    @Test func defaultsToThePanelAndStartsClosed() {
        let defaults = UserDefaults(suiteName: "AssistantPresentationTests-\(UUID().uuidString)")!
        let presentation = AssistantPresentation(defaults: defaults)
        #expect(presentation.defaultPlacement == .panel)
        #expect(!presentation.isOpen)
        #expect(!presentation.showsPanel && !presentation.showsWindow)
    }

    @Test func switchMovesToTheOtherPlaceAndBackAgain() {
        let presentation = presentation(default: .panel)
        presentation.toggleOpen()
        #expect(presentation.showsPanel)

        presentation.switchPlacement()
        #expect(presentation.showsWindow)
        #expect(!presentation.showsPanel)

        presentation.switchPlacement()
        #expect(presentation.showsPanel)
        #expect(presentation.temporaryPlacement == nil)
    }

    @Test func switchOpensAClosedAssistant() {
        let presentation = presentation(default: .panel)
        presentation.switchPlacement()
        #expect(presentation.isOpen)
        #expect(presentation.showsWindow)
    }

    @Test func closingATemporaryWindowReturnsToThePanel() {
        let presentation = presentation(default: .panel)
        presentation.toggleOpen()
        presentation.switchPlacement()
        presentation.windowClosed()
        #expect(presentation.showsPanel)
    }

    @Test func closingTheDefaultWindowClosesTheAssistant() {
        let presentation = presentation(default: .window)
        presentation.toggleOpen()
        #expect(presentation.showsWindow)
        presentation.windowClosed()
        #expect(!presentation.isOpen)
    }

    @Test func closingForgetsTheTemporaryPlace() {
        let presentation = presentation(default: .panel)
        presentation.switchPlacement()
        presentation.toggleOpen()
        #expect(!presentation.isOpen)
        presentation.toggleOpen()
        #expect(presentation.showsPanel)
    }

    @Test func theDefaultIsStoredInUserDefaults() {
        let defaults = UserDefaults(suiteName: "AssistantPresentationTests-\(UUID().uuidString)")!
        AssistantPresentation(defaults: defaults).defaultPlacement = .window
        #expect(defaults.string(forKey: AssistantPresentation.placementKey) == "window")
        #expect(AssistantPresentation(defaults: defaults).defaultPlacement == .window)
    }
}
