// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added for the host's UI Playground; shows the Apple Intelligence card and its model-list row in every availability state. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// Every state Apple Intelligence can be in, as the settings card and as the model list
/// shows it, so they can be compared without changing the Mac's settings.
public struct OnDeviceStatusSample: View {
    public init() {}

    public var body: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(OnDeviceAvailability.allCases, id: \.self) { availability in
                    OnDeviceStatusCard(availability: availability, onCheck: {})
                        .frame(width: 460)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach([OnDeviceAvailability.available, .appleIntelligenceNotEnabled, .requiresNewerOS], id: \.self) {
                    availability in
                    Self.modelList(availability)
                        .frame(width: 300)
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
        }
    }

    /// The model list with the two CLIs and Apple Intelligence in `availability`.
    private static func modelList(_ availability: OnDeviceAvailability) -> some View {
        let entries = [
            ModelCatalog.Entry(provider: .claude, option: ModelOption(id: "sonnet", name: "Sonnet")),
            ModelCatalog.Entry(provider: .codex, option: ModelOption(id: "luna", name: "6 Luna")),
            ModelCatalog.Entry(
                provider: .appleIntelligence, option: ModelOption(id: "system", name: "Apple Intelligence")),
        ]
        return VStack(alignment: .leading, spacing: 1) {
            ForEach(entries) { entry in
                let reason = entry.provider == .appleIntelligence ? ModelList.shortReason(availability) : nil
                ModelListRow(
                    entry: entry, detail: reason ?? ModelList.providerDetail(entry.provider), showsIcon: true,
                    rowHeight: 46,
                    isSelected: entry.provider == .claude, isEnabled: reason == nil
                ) {}
            }
        }
        .padding(6)
    }
}
