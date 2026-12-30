// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): taken out of the Models settings page, so that the host's welcome tour shows the same card. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// A model's effort and fast mode for new conversations, on the composer's effort card.
public struct ModelEffortEditor: View {
    @Environment(AppModel.self) private var model
    let pin: ModelPin

    public init(pin: ModelPin) { self.pin = pin }

    public var body: some View {
        let settings = model.settings
        let option = model.providers.model(pin.modelID, for: pin.provider)
        EffortSliderCard(
            modelName: option?.shortName ?? pin.modelID,
            provider: pin.provider,
            efforts: option?.efforts ?? [],
            defaultEffort: option?.defaultEffort,
            supportsFast: option?.supportsFast ?? false,
            effort: Binding(
                get: { settings.preference(for: pin.provider, model: pin.modelID).effort },
                set: { effort in change { $0.effort = effort } }),
            fastMode: Binding(
                get: { settings.preference(for: pin.provider, model: pin.modelID).fastMode },
                set: { isOn in change { $0.fastMode = isOn } }),
            onReset: { settings.setPreference(ModelPreference(), for: pin.provider, model: pin.modelID) }
        )
    }

    private func change(_ edit: (inout ModelPreference) -> Void) {
        var preference = model.settings.preference(for: pin.provider, model: pin.modelID)
        edit(&preference)
        model.settings.setPreference(preference, for: pin.provider, model: pin.modelID)
    }
}
