// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import SwiftUI
import Testing

@testable import MCVector

@Suite("ServerListPreview")
struct ServerListPreviewTests {
    // MARK: Player slots

    @Test func theSlotsAreMaxPlayersWhenItIsAWholeNumber() {
        #expect(ServerListPreview.slots("20") == 20)
        #expect(ServerListPreview.slots("12") == 12)
        #expect(ServerListPreview.slots("0") == 0)
    }

    @Test func theSlotsFallBackToTwentyWhenItIsNotAWholeNumber() {
        #expect(ServerListPreview.slots("") == 20)
        #expect(ServerListPreview.slots("many") == 20)
        #expect(ServerListPreview.slots("20.5") == 20)
    }

    // MARK: MOTD

    @Test func anEmptyMOTDShowsTheDefaultLine() {
        #expect(ServerListPreview.motdLines("") == [[MinecraftText.Run(text: "A Minecraft Server")]])
    }

    @Test func aMOTDShowsAtMostTwoLines() {
        let lines = ServerListPreview.motdLines("First\nSecond\nThird")
        #expect(lines.map { $0.map(\.text).joined() } == ["First", "Second"])
    }

    @Test func aColorCodeColorsItsText() {
        #expect(ServerListPreview.motdLines("§cRed") == [[MinecraftText.Run(text: "Red", color: 0xFF5555)]])
    }

    @Test func textWithoutAColorIsGray() {
        #expect(ServerListPreview.color(of: MinecraftText.Run(text: "plain")) == 0xAAAAAA)
    }

    @Test func aGivenColorIsKeptEvenWhenItIsBlack() {
        #expect(ServerListPreview.color(of: MinecraftText.Run(text: "red", color: 0xFF5555)) == 0xFF5555)
        #expect(ServerListPreview.color(of: MinecraftText.Run(text: "black", color: 0)) == 0)
    }

    @Test func hexColorsReadRedGreenAndBlueInOrder() {
        #expect(Color(hex: 0xFF0000) == Color(red: 1, green: 0, blue: 0))
        #expect(Color(hex: 0x00FF00) == Color(red: 0, green: 1, blue: 0))
        #expect(Color(hex: 0x0000FF) == Color(red: 0, green: 0, blue: 1))
    }
}
