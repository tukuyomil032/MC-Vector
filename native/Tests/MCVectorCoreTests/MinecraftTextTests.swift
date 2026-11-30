// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

@Suite("Minecraft formatted text")
struct MinecraftTextTests {
    @Test func plainTextIsOneDefaultRun() {
        #expect(MinecraftText.lines("A Minecraft Server") == [[.init(text: "A Minecraft Server")]])
    }

    @Test func colorCodesStartNewRunsAndResetStyles() {
        let lines = MinecraftText.lines("§l§aHello §cWorld")
        #expect(
            lines == [[.init(text: "Hello ", color: 0x55FF55), .init(text: "World", color: 0xFF5555)]])
    }

    @Test func stylesStackUntilReset() {
        let lines = MinecraftText.lines("§6§lBold§r plain")
        #expect(lines == [[.init(text: "Bold", color: 0xFFAA00, bold: true), .init(text: " plain")]])
    }

    @Test func escapesFromThePropertiesFileAreRead() {
        let lines = MinecraftText.lines("\\u00A7bTop\\nBottom")
        #expect(lines == [[.init(text: "Top", color: 0x55FFFF)], [.init(text: "Bottom", color: 0x55FFFF)]])
    }

    @Test func obfuscatedAndUnknownCodesAreDropped() {
        #expect(MinecraftText.lines("§kx§zy") == [[.init(text: "xy")]])
    }
}
