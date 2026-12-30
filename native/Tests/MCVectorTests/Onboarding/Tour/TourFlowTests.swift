// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@MainActor
@Suite("Tour flow")
struct TourFlowTests {
    @Test("The tour can end with the icon's jump or without it")
    func ends() {
        let flow = TourFlow(page: .ready)
        flow.leave()
        #expect(flow.isLeaving && flow.landing == nil)
        let landing = TourLanding(icon: .zero, window: .zero)
        flow.fly(to: landing)
        #expect(flow.landing == landing)
    }

    @Test("Next and back walk through every page and stop at the ends")
    func order() {
        let flow = TourFlow()
        #expect(!flow.canGoBack(hasAI: true))
        var walked = [flow.page]
        while flow.advance(hasAI: true) { walked.append(flow.page) }
        #expect(walked == TourPage.allCases)
        #expect(flow.isLast)
        #expect(flow.steps == TourPage.allCases.count - 1)
        var back = [flow.page]
        while flow.goBack(hasAI: true) { back.append(flow.page) }
        #expect(back == TourPage.allCases.reversed())
        #expect(!flow.movesForward)
    }

    @Test("Without any AI the models' page is left out, both ways")
    func skipsModels() {
        let flow = TourFlow(page: .providers)
        flow.advance(hasAI: false)
        #expect(flow.page == .ready)
        flow.goBack(hasAI: false)
        #expect(flow.page == .providers)
    }

    @Test("Switching the last AI off on the models' page still leads on and back")
    func modelsPageDisappears() {
        let forward = TourFlow(page: .models)
        forward.advance(hasAI: false)
        #expect(forward.page == .ready)
        let backward = TourFlow(page: .models)
        #expect(backward.canGoBack(hasAI: false))
        backward.goBack(hasAI: false)
        #expect(backward.page == .providers)
    }

    @Test("The same thing travels between two pages whichever way the step goes")
    func carries() {
        let flow = TourFlow(page: .plugins)
        flow.advance(hasAI: true)
        #expect(flow.carried == .pluginsFolder && flow.movesForward)
        flow.goBack(hasAI: true)
        #expect(flow.carried == .pluginsFolder && !flow.movesForward)
    }

    @Test("Only someone without servers is told to add the first one")
    func lastWords() {
        #expect(TourFlow(page: .ready).textKey == "onboarding.tour.ready.text")
        #expect(TourFlow(page: .ready, hasServers: true).textKey == "onboarding.tour.ready.textWithServers")
        #expect(TourFlow(page: .server, hasServers: true).textKey == TourPage.server.textKey)
    }
}
