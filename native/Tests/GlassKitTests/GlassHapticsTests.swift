// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

struct GlassHapticsTests {
    @Test func gateDefaultsToTuningIntervalAndStartsEmpty() {
        let gate = GlassHapticGate()

        #expect(gate.interval == GlassTuning.hapticInterval)
        #expect(gate.lastPlayed == nil)
    }

    @Test func disabledHapticDoesNotRecordAndEnabledHapticDoes() {
        var gate = GlassHapticGate()

        let disabledBeforeFirstPlay = gate.shouldPlay(at: 0, enabled: false)
        #expect(!disabledBeforeFirstPlay)
        #expect(gate.lastPlayed == nil)
        let firstEnabled = gate.shouldPlay(at: 0, enabled: true)
        #expect(firstEnabled)
        #expect(gate.lastPlayed == 0)
        let disabledAfterFirstPlay = gate.shouldPlay(at: 0.1, enabled: false)
        #expect(!disabledAfterFirstPlay)
        #expect(gate.lastPlayed == 0)
        let skipped = gate.shouldPlay(at: 0.1, enabled: true)
        #expect(!skipped)
        #expect(gate.lastPlayed == 0)
        let allowedAfterOriginalInterval = gate.shouldPlay(at: GlassTuning.hapticInterval, enabled: true)
        #expect(allowedAfterOriginalInterval)
        #expect(gate.lastPlayed == GlassTuning.hapticInterval)
    }

    @Test func exactIntervalBoundaryAllowsNextHaptic() {
        var gate = GlassHapticGate()

        let first = gate.shouldPlay(at: 0, enabled: true)
        #expect(first)
        let atBoundary = gate.shouldPlay(at: GlassTuning.hapticInterval, enabled: true)
        #expect(atBoundary)
        #expect(gate.lastPlayed == GlassTuning.hapticInterval)
    }

    @Test func customIntervalUsesItsExactBoundary() {
        var gate = GlassHapticGate(interval: 1)

        let first = gate.shouldPlay(at: 10, enabled: true)
        #expect(first)
        let withinInterval = gate.shouldPlay(at: 10.999, enabled: true)
        #expect(!withinInterval)
        let atBoundary = gate.shouldPlay(at: 11, enabled: true)
        #expect(atBoundary)
        #expect(gate.lastPlayed == 11)
    }

    @Test func environmentHapticsAreOptIn() {
        #expect(EnvironmentValues().glassHaptics == false)
    }
}
