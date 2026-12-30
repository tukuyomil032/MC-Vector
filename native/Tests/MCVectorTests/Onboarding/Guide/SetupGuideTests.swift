// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

/// The steps of the setup guide, from what the app shows.
@Suite("Setup guide")
struct SetupGuideTests {
    private typealias Facts = SetupGuide.Facts

    private func made(jarInstalled: Bool = true) -> SetupGuide {
        var guide = SetupGuide()
        guide.advance(Facts(sheet: .addServer, isCreating: true))
        guide.created("one", jarInstalled: jarInstalled)
        return guide
    }

    @Test func theSheetsDecideTheStepsBeforeTheServer() {
        var guide = SetupGuide()
        #expect(guide.step == .add)
        guide.advance(Facts(sheet: .addServerChoice))
        #expect(guide.step == .method)
        guide.advance(Facts(sheet: .addServer))
        #expect(guide.step == .form(isImport: false))
        guide.advance(Facts(sheet: .importServer))
        #expect(guide.step == .form(isImport: true))
    }

    @Test func cancellingLeadsBackToTheStart() {
        for sheet in [ActiveSheet.addServerChoice, .addServer, .importServer] {
            var guide = SetupGuide()
            guide.advance(Facts(sheet: sheet))
            guide.advance(Facts())
            #expect(guide.step == .add)
            #expect(!guide.isOver)
        }
    }

    @Test func nothingIsLitWhileTheServerIsMadeAndAFailureShowsTheFormAgain() {
        var guide = SetupGuide()
        guide.advance(Facts(sheet: .addServer, isCreating: true))
        #expect(guide.step == .creating)
        #expect(guide.step.name == nil)
        guide.advance(Facts(sheet: .addServer))
        #expect(guide.step == .form(isImport: false))
    }

    @Test func aServerWithoutItsJarWaitsForThePerson() {
        var guide = made(jarInstalled: false)
        guide.advance(Facts())
        #expect(guide.step == .manualJar)
        guide.goOn()
        #expect(guide.step == .start)
    }

    @Test func theWayToARunningServer() {
        var guide = made()
        guide.advance(Facts())
        #expect(guide.step == .start)
        guide.advance(Facts(asksEula: true))
        #expect(guide.step == .eula)
        guide.advance(Facts(status: "starting"))
        #expect(guide.step == .booting(isSlow: false))
        // Online only means that the process runs.
        guide.advance(Facts(status: "online"))
        #expect(guide.step == .booting(isSlow: false))
        guide.advance(Facts(status: "online", logSaysDone: true))
        #expect(guide.step == .done)
        guide.goOn()
        #expect(guide.step == .join)
        guide.goOn()
        #expect(guide.isOver)
    }

    @Test func javaIsAskedForAndDownloaded() {
        var guide = made()
        guide.advance(Facts(status: "starting", asksJava: true))
        #expect(guide.step == .java)
        guide.advance(Facts(downloadsJava: true))
        #expect(guide.step == .downloadingJava)
        // The download failed: the app says so, and the button is there again.
        guide.advance(Facts(secondsIdle: 1))
        #expect(guide.step == .start)
    }

    @Test func aNoEndsTheGuideButOnlyOnceNothingFollows() {
        for facts in [Facts(asksEula: true), Facts(asksJava: true)] {
            var guide = made()
            guide.advance(facts)
            // Between the answer and the start nothing goes on for a moment.
            guide.advance(Facts(secondsIdle: 0.1))
            #expect(!guide.isOver)
            guide.advance(Facts(secondsIdle: SetupGuide.settling))
            #expect(guide.isOver)
        }
    }

    @Test func aSlowStartPointsToTheConsole() {
        var guide = made()
        guide.advance(Facts(status: "online", secondsBooting: SetupGuide.slowBoot - 1))
        #expect(guide.step == .booting(isSlow: false))
        guide.advance(Facts(status: "online", secondsBooting: SetupGuide.slowBoot))
        #expect(guide.step == .booting(isSlow: true))
        guide.advance(Facts(status: "online", logSaysDone: true, secondsBooting: 200))
        #expect(guide.step == .done)
    }

    @Test func aCrashOffersAnotherStart() {
        var guide = made()
        guide.advance(Facts(status: "starting"))
        guide.advance(Facts(status: "crashed"))
        #expect(guide.step == .crashed)
        guide.advance(Facts(status: "crashed", secondsIdle: 5))
        #expect(guide.step == .crashed)
        guide.advance(Facts(status: "starting"))
        #expect(guide.step == .booting(isSlow: false))
    }

    @Test func aStatusThatIsLateIsNotAStop() {
        var guide = made()
        guide.advance(Facts(status: "starting"))
        guide.advance(Facts(status: "offline", secondsIdle: 0.05))
        #expect(guide.step == .booting(isSlow: false))
        guide.advance(Facts(status: "offline", secondsIdle: 1))
        #expect(guide.step == .crashed)
    }

    @Test func aDeletedServerEndsIt() {
        var guide = made()
        guide.advance(Facts(serverExists: false))
        #expect(guide.isOver)
    }

    @Test func aServerThatIsThereAlreadyOnlyNeedsTheStart() {
        #expect(SetupGuide(serverID: "one").step == .start)
        #expect(SetupGuide(serverID: "one", isOnline: true).step == .join)
    }

    @Test("Every step's card has its texts in both languages")
    func texts() {
        let steps: [SetupGuide.Step] = [
            .add, .method, .form(isImport: false), .form(isImport: true), .creating, .manualJar, .start, .eula, .java,
            .downloadingJava, .booting(isSlow: false), .booting(isSlow: true), .crashed, .done, .join,
        ]
        for step in steps {
            for canPressStart in [true, false] {
                guard let card = GuideCardContent(step: step, canPressStart: canPressStart, address: "a") else {
                    #expect(step == .creating)
                    continue
                }
                for key in [card.titleKey, card.textKey, card.endKey] + (card.action == nil ? [] : [card.actionKey]) {
                    #expect(StringCatalog.entries[key] != nil, "\(key)")
                }
            }
        }
    }
}
