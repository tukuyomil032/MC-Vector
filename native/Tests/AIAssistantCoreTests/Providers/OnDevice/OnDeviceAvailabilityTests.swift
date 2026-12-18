// SPDX-License-Identifier: AGPL-3.0-only
import Testing

@testable import AIAssistantCore

#if canImport(FoundationModels)
    import FoundationModels
#endif

struct OnDeviceAvailabilityTests {
    @Test func platformFallbackAndInvalidOverride() {
        #expect(OnDeviceAvailability.resolve(environment: [:]) { .requiresNewerOS } == .requiresNewerOS)
        #expect(
            OnDeviceAvailability.resolve(environment: ["MCVECTOR_FORCE_AI_UNAVAILABLE": "invalid"]) {
                .available
            } == .available)
    }

    #if DEBUG
        @Test(arguments: OnDeviceAvailability.allCases.filter { $0 != .available })
        func debugOverride(reason: OnDeviceAvailability) {
            #expect(
                OnDeviceAvailability.resolve(environment: ["MCVECTOR_FORCE_AI_UNAVAILABLE": reason.rawValue]) {
                    Issue.record("Forced status consulted the platform")
                    return .available
                } == reason)
        }
    #endif

    #if canImport(FoundationModels)
        @Test func foundationModelsMapping() {
            guard #available(macOS 26, *) else { return }
            #expect(OnDeviceAvailability(.available) == .available)
            #expect(OnDeviceAvailability(.unavailable(.deviceNotEligible)) == .deviceNotEligible)
            #expect(OnDeviceAvailability(.unavailable(.appleIntelligenceNotEnabled)) == .appleIntelligenceNotEnabled)
            #expect(OnDeviceAvailability(.unavailable(.modelNotReady)) == .modelNotReady)
        }
    #endif
}
