// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("FilesModel selection")
@MainActor
struct FilesModelSelectionTests {
    private func openRows(_ name: String, names: [String] = ["a.txt", "b.txt", "c.txt"]) async throws -> FilesModel {
        let (url, relative) = try TestCore.workspace("selection-\(name)")
        for file in names {
            try TestDirectory.write("contents\n", to: file, in: url)
        }
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [relative])
        await model.reload()
        return model
    }

    @Test func plainClickReplacesTheSelectionAndMovesTheAnchor() async throws {
        let model = try await openRows("plain-click")
        model.selection = ["a.txt", "c.txt"]
        model.selectionAnchor = "c.txt"

        model.click("b.txt", modifiers: [])

        #expect(model.selection == ["b.txt"])
        #expect(model.selectionAnchor == "b.txt")
    }

    @Test func commandClickTogglesOneNameAndKeepsOtherSelection() async throws {
        let model = try await openRows("command-click")
        model.selection = ["a.txt", "c.txt"]
        model.selectionAnchor = "a.txt"

        model.click("b.txt", modifiers: .command)
        #expect(model.selection == ["a.txt", "b.txt", "c.txt"])
        #expect(model.selectionAnchor == "b.txt")

        model.click("a.txt", modifiers: .command)
        #expect(model.selection == ["b.txt", "c.txt"])
        #expect(model.selectionAnchor == "a.txt")
    }

    @Test func shiftClickSelectsTheInclusiveRangeInEitherDirection() async throws {
        let model = try await openRows("shift-click")
        model.selection = ["b.txt"]
        model.selectionAnchor = "b.txt"

        model.click("c.txt", modifiers: .shift)
        #expect(model.selection == ["b.txt", "c.txt"])
        #expect(model.selectionAnchor == "b.txt")

        model.click("a.txt", modifiers: .shift)
        #expect(model.selection == ["a.txt", "b.txt", "c.txt"])
        #expect(model.selectionAnchor == "b.txt")
    }

    @Test func shiftWithoutAUsableAnchorFallsBackToPlainClick() async throws {
        let model = try await openRows("shift-no-anchor")
        model.selection = ["a.txt"]
        model.selectionAnchor = nil

        model.click("c.txt", modifiers: .shift)
        #expect(model.selection == ["c.txt"])
        #expect(model.selectionAnchor == "c.txt")

        model.selection = ["a.txt"]
        model.selectionAnchor = "removed.txt"
        model.click("b.txt", modifiers: .shift)
        #expect(model.selection == ["b.txt"])
        #expect(model.selectionAnchor == "b.txt")
    }

    @Test func movingSelectionChoosesTheFirstOrLastWhenNothingIsSelected() async throws {
        let model = try await openRows("move-no-selection")

        model.moveSelection(by: 1)
        #expect(model.selection == ["a.txt"])
        #expect(model.selectionAnchor == "a.txt")

        model.selection = []
        model.selectionAnchor = nil
        model.moveSelection(by: -1)
        #expect(model.selection == ["c.txt"])
        #expect(model.selectionAnchor == "c.txt")
    }

    @Test func movingSelectionUsesTheAnchorAndClampsAtBothEnds() async throws {
        let model = try await openRows("move-anchor")
        model.selection = ["a.txt", "c.txt"]
        model.selectionAnchor = "a.txt"

        model.moveSelection(by: 1)
        #expect(model.selection == ["b.txt"])
        #expect(model.selectionAnchor == "b.txt")

        model.moveSelection(by: -20)
        #expect(model.selection == ["a.txt"])
        #expect(model.selectionAnchor == "a.txt")

        model.moveSelection(by: 20)
        #expect(model.selection == ["c.txt"])
        #expect(model.selectionAnchor == "c.txt")

        model.selection = ["b.txt"]
        model.selectionAnchor = "removed.txt"
        model.moveSelection(by: 1)
        #expect(model.selection == ["c.txt"])
        #expect(model.selectionAnchor == "c.txt")
    }

    @Test func movingSelectionWithNoRowsLeavesTheSelectionAlone() async throws {
        let model = try await openRows("move-empty", names: [])
        model.selection = ["stale.txt"]
        model.selectionAnchor = "stale.txt"

        model.moveSelection(by: 1)

        #expect(model.selection == ["stale.txt"])
        #expect(model.selectionAnchor == "stale.txt")
    }

    @Test func showInfoOnlyTogglesForOneSelectedName() async throws {
        let model = try await openRows("show-info")
        model.showInfo()
        #expect(model.infoTarget == nil)

        model.selection = ["a.txt", "b.txt"]
        model.showInfo()
        #expect(model.infoTarget == nil)

        model.selection = ["a.txt"]
        model.showInfo()
        #expect(model.infoTarget == "a.txt")
        model.showInfo()
        #expect(model.infoTarget == nil)
    }

    @Test func focusedRowPrefersTheSelectedAnchorThenTheFirstSelectedRow() async throws {
        let model = try await openRows("focused-row")
        model.selection = ["a.txt", "c.txt"]
        model.selectionAnchor = "c.txt"
        #expect(model.focusedRow?.name == "c.txt")

        model.selectionAnchor = "b.txt"
        #expect(model.focusedRow?.name == "a.txt")
    }

    @Test func focusedRowFallsBackToTheFirstVisibleRowOrNil() async throws {
        let model = try await openRows("focused-fallback")
        #expect(model.focusedRow?.name == "a.txt")

        model.filter = "no match"
        #expect(model.focusedRow == nil)
    }
}
