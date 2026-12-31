// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AIAssistantCore
import Foundation
import Testing

@testable import AIAssistantUI

@MainActor
struct EffortSliderTests {
    /// The composer lists the chosen models, without those of a provider that is switched off;
    /// with none left it offers every model of the others.
    @Test func modelsOfAProviderSwitchedOffAreNotOffered() throws {
        let suiteName = "assistant-model-catalog-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        let model = AppModel(settings: settings, persistenceEnabled: false, threads: [])
        settings.addToModelList(ModelPin(provider: .codex, modelID: "default"))
        #expect(ModelCatalog.entries(model, including: nil).map(\.provider) == [.codex])
        settings.setEnabled(false, for: .codex)
        let offered = Set(ModelCatalog.entries(model, including: nil).map(\.provider))
        #expect(offered == [.claude, .appleIntelligence])
    }

    /// A greyed-out Apple Intelligence row says why in a few words, and nothing once it can run.
    @Test func everyUnavailableStateHasAShortReason() {
        for availability in OnDeviceAvailability.allCases {
            let reason = ModelList.shortReason(availability)
            if availability == .available {
                #expect(reason == nil)
            } else {
                #expect(reason?.isEmpty == false)
                #expect((reason?.count ?? 0) <= 20)
            }
        }
    }

    @Test func theSecondLineNamesTheCLIOrThisMac() {
        #expect(ModelList.providerDetail(.claude) == "Claude")
        #expect(ModelList.providerDetail(.codex) == "Codex")
        #expect(ModelList.providerDetail(.appleIntelligence) != ProviderKind.appleIntelligence.displayName)
    }
}
