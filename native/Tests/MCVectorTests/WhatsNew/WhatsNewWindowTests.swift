// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("What's new: window")
@MainActor
struct WhatsNewWindowTests {
    private let screen = NSRect(x: 0, y: 0, width: 1024, height: 700)
    private let card = NSSize(width: 660, height: 620)

    private func item(_ id: String, text: String) -> WhatsNewItem {
        WhatsNewItem(id: id, title: "Title", text: text, video: URL(fileURLWithPath: "/nonexistent.mp4"))
    }

    @Test func opensInTheMiddleOfTheMainWindow() {
        let origin = WhatsNewWindow.origin(
            size: card, over: NSRect(x: 100, y: 20, width: 800, height: 660), on: screen)
        #expect(origin == NSPoint(x: 170, y: 40))
    }

    @Test func staysOnTheScreen() {
        let left = WhatsNewWindow.origin(
            size: card, over: NSRect(x: -400, y: -300, width: 600, height: 400), on: screen)
        #expect(left == NSPoint(x: 0, y: 0))
        let right = WhatsNewWindow.origin(size: card, over: NSRect(x: 900, y: 600, width: 600, height: 400), on: screen)
        #expect(right == NSPoint(x: 364, y: 80))
    }

    @Test func aCardTallerThanTheScreenKeepsItsTop() {
        let tall = NSSize(width: 660, height: 800)
        let origin = WhatsNewWindow.origin(size: tall, over: nil, on: screen)
        #expect(origin.y + tall.height == screen.maxY)
    }

    @Test func theRecordingFillsItsSpaceWithoutLosingItsSides() {
        let ratio = TourLayout.film.width / TourLayout.film.height
        #expect(abs(WhatsNewCard.width / WhatsNewCard.recordingHeight - ratio) < 0.01)
        #expect(WhatsNewCard.recordingHeight >= WhatsNewCard.filmHeight)
    }

    @Test func theLongestTextDecidesTheHeight() {
        let short = item("a", text: "Short.")
        let long = item("b", text: String(repeating: "Many words that need several lines. ", count: 8))
        let alone = WhatsNewWindow.size(version: "1.0", items: [short], changes: nil)
        let both = WhatsNewWindow.size(version: "1.0", items: [short, long], changes: nil)
        let other = WhatsNewWindow.size(version: "1.0", items: [long, short], changes: nil)
        #expect(both.height > alone.height + 30)
        #expect(both == other)
    }
}
