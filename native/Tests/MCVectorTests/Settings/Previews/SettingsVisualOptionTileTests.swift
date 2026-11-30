// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("SettingsVisualOptionTile")
struct SettingsVisualOptionTileTests {
    typealias Tile = SettingsVisualOptionTile<EmptyView>

    @Test func onlyAnUnpickedHoveredTileBrightens() {
        #expect(Tile.hoverBrightness(isHovering: true, isSelected: false) == 0.04)
        #expect(Tile.hoverBrightness(isHovering: true, isSelected: true) == 0)
        #expect(Tile.hoverBrightness(isHovering: false, isSelected: false) == 0)
        #expect(Tile.hoverBrightness(isHovering: false, isSelected: true) == 0)
    }

    @Test func thePickedNameIsBoldAndTheOthersAreRegular() {
        #expect(Tile.nameWeight(isSelected: true) == .semibold)
        #expect(Tile.nameWeight(isSelected: false) == .regular)
    }

    @Test func onlyThePickedTileIsReadAsSelected() {
        #expect(Tile.accessibilityTraits(isSelected: true) == .isSelected)
        #expect(Tile.accessibilityTraits(isSelected: false).isEmpty)
    }
}
