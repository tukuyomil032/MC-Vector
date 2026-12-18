// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

#if canImport(FoundationModels)
    import FoundationModels
#endif

public enum OnDeviceAvailability: String, CaseIterable, Sendable {
    case requiresNewerOS
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case available

    public static var current: Self {
        resolve(environment: ProcessInfo.processInfo.environment) {
            #if canImport(FoundationModels)
                if #available(macOS 26, *) {
                    return Self(SystemLanguageModel.default.availability)
                }
            #endif
            return .requiresNewerOS
        }
    }

    static func resolve(environment: [String: String], platform: () -> Self) -> Self {
        #if DEBUG
            if let value = environment["MCVECTOR_FORCE_AI_UNAVAILABLE"],
                let reason = Self(rawValue: value), reason != .available
            {
                return reason
            }
        #endif
        return platform()
    }

    public var localizationKey: String { "native.assistant.onDevice.\(rawValue)" }

    /// English, for when the app has no translation.
    public var defaultMessage: String {
        switch self {
        case .requiresNewerOS: "Requires macOS 26 or later"
        case .deviceNotEligible: "This Mac does not support Apple Intelligence"
        case .appleIntelligenceNotEnabled: "Turn on Apple Intelligence in System Settings"
        case .modelNotReady: "The model is still downloading"
        case .available: "Ready on this Mac"
        }
    }

    #if canImport(FoundationModels)
        @available(macOS 26, *)
        init(_ availability: SystemLanguageModel.Availability) {
            switch availability {
            case .available: self = .available
            case .unavailable(.deviceNotEligible): self = .deviceNotEligible
            case .unavailable(.appleIntelligenceNotEnabled): self = .appleIntelligenceNotEnabled
            case .unavailable(.modelNotReady): self = .modelNotReady
            @unknown default: self = .modelNotReady
            }
        }
    #endif
}
