// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("StepIndicator")
@MainActor
struct StepIndicatorTests {
    @Test func stepsBeforeTheCurrentAreDoneAndAfterAreUpcoming() {
        #expect(StepIndicator.mark(0, current: 1) == .done)
        #expect(StepIndicator.mark(1, current: 1) == .current)
        #expect(StepIndicator.mark(2, current: 1) == .upcoming)
    }

    @Test func pastTheLastStepEveryStepIsDone() {
        for index in 0..<3 {
            #expect(StepIndicator.mark(index, current: 3) == .done)
        }
    }

    @Test func theFirstStepHasNoLineInAndTheLastNoLineOut() {
        #expect(StepIndicator.connectors(0, count: 3, current: 0).into.hidden)
        #expect(!StepIndicator.connectors(0, count: 3, current: 0).out.hidden)
        #expect(StepIndicator.connectors(2, count: 3, current: 0).out.hidden)
        #expect(!StepIndicator.connectors(1, count: 3, current: 0).into.hidden)
    }

    @Test func linesFillUpToTheCurrentStep() {
        let current = 1
        #expect(StepIndicator.connectors(0, count: 3, current: current).out.filled)
        #expect(StepIndicator.connectors(1, count: 3, current: current).into.filled)
        #expect(!StepIndicator.connectors(1, count: 3, current: current).out.filled)
        #expect(!StepIndicator.connectors(2, count: 3, current: current).into.filled)
    }

    @Test func aSingleStepHasNoVisibleLines() {
        let lines = StepIndicator.connectors(0, count: 1, current: 0)
        #expect(lines.into.hidden)
        #expect(lines.out.hidden)
    }
}
