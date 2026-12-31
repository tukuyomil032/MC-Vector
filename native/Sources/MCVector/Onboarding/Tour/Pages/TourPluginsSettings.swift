// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// How the plugin browser looks and what it may download.
struct TourPluginsSettings: View {
    @Bindable var preferences: TourPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 44) {
            TourSetting(title: L10n.t("onboarding.tour.plugins.header")) {
                SettingsVisualPicker(
                    options: PluginsHeaderLayout.allCases, selection: $preferences.pluginsHeader,
                    title: { L10n.t("onboarding.tour.plugins.header.\($0.rawValue)") },
                    thumbnail: { PluginsHeaderThumbnail(layout: $0) })
            }
            TourSetting(title: L10n.t("onboarding.tour.plugins.paging")) {
                SettingsVisualPicker(
                    options: PluginsPaging.allCases, selection: $preferences.pluginsPaging,
                    title: { L10n.t("onboarding.tour.plugins.paging.\($0.rawValue)") },
                    thumbnail: { PluginsPagingThumbnail(paging: $0) })
            }
            TourSetting(title: L10n.t("onboarding.tour.plugins.unverified")) {
                VStack(spacing: 10) {
                    Toggle(
                        L10n.t("onboarding.tour.plugins.unverified"),
                        isOn: Binding(
                            get: { preferences.allowsUnverified },
                            set: { allows in withAnimation(Motion.snappy) { preferences.setAllowsUnverified(allows) } })
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.large)
                    Text(preferences.error?.uiText ?? L10n.t("onboarding.tour.plugins.unverified.note"))
                        .font(.system(size: 11))
                        .foregroundStyle(preferences.error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 168)
                .padding(.top, 8)
            }
        }
    }
}
