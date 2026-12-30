// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("Tour opening")
struct TourOpeningTests {
    private let pen = (x: 210.0, y: 20.0)
    private let frames = stride(from: 0, through: TourOpening.duration, by: 1.0 / 60)

    @Test("“hello” is written, rests and gathers into the pen's end")
    func hello() throws {
        #expect(TourOpening.hello(at: 0.3) == nil)
        #expect(TourOpening.hello(at: 2.6) == 0...1)
        let gathering = try #require(TourOpening.hello(at: 3.1))
        #expect(gathering.lowerBound > 0.1 && gathering.upperBound == 1)
        #expect(TourOpening.hello(at: 3.5) == nil)
    }

    @Test("The icon comes out of the pen's end and stands in the middle under the app's name")
    func iconArrives() throws {
        let first = try #require(TourOpening.icon(at: 3.31, pen: pen))
        #expect(abs(first.across - pen.x) < 5 && first.size < 10)
        let resting = try #require(TourOpening.icon(at: 4.7, pen: pen))
        #expect(abs(resting.across) < 1 && abs(resting.size - TourOpening.iconSize) < 2)
        #expect(TourOpening.words(at: 4.5)?.clip == nil)
        #expect(try #require(TourOpening.words(at: 4.5)).opacity > 0.9)
    }

    @Test("The last picture is the first page's icon, alone and at its size")
    func end() throws {
        let icon = try #require(TourOpening.icon(at: TourOpening.duration, pen: pen))
        #expect(icon.across == 0 && icon.down == 0 && icon.opacity == 1)
        #expect(abs(icon.size - TourOpening.iconSize) < 1)
        #expect(TourOpening.clips.indices.allSatisfy { TourOpening.card($0, at: TourOpening.duration) == nil })
        #expect(TourOpening.words(at: TourOpening.duration) == nil)
        #expect(abs(TourOpening.closeLight(at: TourOpening.duration) - 0.06) < 0.001)
    }

    @Test("Each recording has the middle to itself for a while, with its own words", arguments: 0..<4)
    func turns(_ index: Int) throws {
        let time = TourOpening.start(of: index) + 1.5
        let card = try #require(TourOpening.card(index, at: time))
        #expect(abs(card.across) < 10 && card.down == 0 && card.scale > 0.98 && card.opacity == 1)
        #expect(TourOpening.words(at: time)?.clip == index)
        for other in TourOpening.clips.indices where other != index {
            guard let small = TourOpening.card(other, at: time) else { continue }
            #expect(abs(small.across) > 500 && small.scale < 0.35)
        }
    }

    @Test("Nothing that can be seen jumps from one frame to the next")
    func smooth() {
        for index in TourOpening.clips.indices {
            var last: TourOpening.Card?
            for time in frames {
                let card = TourOpening.card(index, at: time)
                if let last, let card {
                    #expect(abs(card.across - last.across) < 45, "clip \(index) at \(time)")
                    #expect(abs(card.down - last.down) < 15, "clip \(index) at \(time)")
                    #expect(abs(card.scale - last.scale) < 0.06 && abs(card.turn - last.turn) < 3)
                } else {
                    #expect((card ?? last)?.opacity ?? 0 < 0.1, "clip \(index) at \(time)")
                }
                last = card
            }
        }
        var last: TourOpening.Icon?
        for time in frames {
            let icon = TourOpening.icon(at: time, pen: pen)
            if let last, let icon {
                #expect(abs(icon.size - last.size) < 20)
            } else {
                #expect((icon ?? last)?.opacity ?? 0 < 0.1, "icon at \(time)")
            }
            last = icon
        }
    }

    @Test("Every recording's words are there in both languages")
    func words() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Resources/native-strings.json").standardized
        let strings = try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: url))
        for clip in TourOpening.clips {
            let words = strings["onboarding.tour.opening.\(clip.page.rawValue)"]
            #expect(words?["ja"]?.isEmpty == false && words?["en"]?.isEmpty == false)
        }
    }
}
