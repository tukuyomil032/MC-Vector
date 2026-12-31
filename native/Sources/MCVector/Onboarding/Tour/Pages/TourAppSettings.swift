// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import FilesKit
import GlassKit
import SwiftUI

/// How the server's files look.
struct TourFilesSettings: View {
    @Bindable var preferences: TourPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 34) {
            TourSetting(title: L10n.t("onboarding.tour.files.view")) {
                SettingsVisualPicker(
                    options: FilesViewMode.allCases, selection: $preferences.filesView,
                    size: CGSize(width: 70, height: 50), title: { L10n.t($0.titleKey) },
                    thumbnail: { FilesViewModeThumbnail(mode: $0) })
            }
            icons("onboarding.tour.files.fileIcons", $preferences.fileIcons, isDirectory: false)
            icons("onboarding.tour.files.folderIcons", $preferences.folderIcons, isDirectory: true)
            TourSwitch(title: L10n.t("onboarding.tour.files.hidden"), isOn: $preferences.showsHiddenFiles)
        }
    }

    private func icons(_ key: String, _ style: Binding<FileIconStyle>, isDirectory: Bool) -> some View {
        TourSetting(title: L10n.t(key)) {
            SettingsVisualPicker(
                options: FileIconStyle.allCases, selection: style, size: CGSize(width: 70, height: 50),
                title: { L10n.t($0.titleKey) },
                thumbnail: { FileIconStyleThumbnail(style: $0, isDirectory: isDirectory) })
        }
    }
}

/// The editor's colors and help.
struct TourEditorSettings: View {
    @Bindable var editor: EditorSettings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .top, spacing: 34) {
            TourSetting(title: L10n.t("onboarding.tour.editor.theme")) {
                SettingsVisualPicker(
                    options: EditorThemes.all.map(\.id), selection: $editor.themeID,
                    size: CGSize(width: 58, height: 50), title: { EditorThemes.theme(id: $0)?.name ?? $0 },
                    thumbnail: { id in
                        if let palette = EditorThemes.theme(id: id)?.palette(dark: colorScheme == .dark) {
                            ThemeSample(palette: palette)
                                .fixedSize()
                                .scaleEffect(0.62, anchor: .topLeading)
                                .padding(6)
                                .frame(width: 58, height: 50, alignment: .topLeading)
                                .background(palette.background.color)
                        }
                    })
            }
            TourSetting(title: L10n.t("onboarding.tour.editor.fontSize")) {
                HStack(spacing: 10) {
                    Slider(value: $editor.fontSize, in: EditorSettings.fontSizes, step: 1)
                        .labelsHidden()
                        .frame(width: 96)
                        .accessibilityLabel(L10n.t("onboarding.tour.editor.fontSize"))
                    Text(verbatim: "\(Int(editor.fontSize))")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText(value: editor.fontSize))
                        .animation(Motion.snappy, value: editor.fontSize)
                        .frame(width: 22, alignment: .leading)
                }
                .padding(.top, 12)
            }
            TourSwitch(title: L10n.t("onboarding.tour.editor.suggest"), isOn: $editor.suggestWhileTyping)
        }
    }
}

struct TourBackupsSettings: View {
    @Bindable var preferences: TourPreferences

    var body: some View {
        TourSetting(title: L10n.t("onboarding.tour.backups.layout")) {
            SettingsVisualPicker(
                options: BackupsLayout.allCases, selection: $preferences.backupsLayout,
                title: { L10n.t($0.titleKey) }, thumbnail: { BackupsLayoutThumbnail(layout: $0) })
        }
    }
}

/// Where the assistant opens, and how much its approval cards say.
struct TourAssistantSettings: View {
    @Bindable var settings: AssistantSettings

    var body: some View {
        HStack(alignment: .top, spacing: 44) {
            TourSetting(title: L10n.t("native.assistant.settings.placement")) {
                TourChoice(
                    options: AssistantPlacementDefault.allCases, selection: $settings.placementDefault,
                    title: { L10n.t("native.assistant.settings.placement.\($0.rawValue)") })
            }
            TourSetting(title: L10n.t("native.assistant.settings.approvalDetail")) {
                TourChoice(
                    options: ApprovalDetail.allCases, selection: $settings.approvalDetail,
                    title: { L10n.t("native.assistant.settings.approvalDetail.\($0.rawValue)") })
            }
        }
    }
}

struct TourWelcomeSettings: View {
    let preferences: TourPreferences

    var body: some View {
        TourSetting(title: L10n.t("onboarding.tour.welcome.language")) {
            TourChoice(
                options: ["ja", "en"],
                selection: Binding(get: { L10n.language }, set: { preferences.setLanguage($0) }),
                // Each language by its own name, for whoever cannot read the other one.
                title: { $0 == "ja" ? "日本語" : "English" })
        }
    }
}

struct TourReadySettings: View {
    let preferences: TourPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 44) {
            TourSetting(title: L10n.t("onboarding.tour.ready.channel")) {
                TourChoice(
                    options: UpdateChannel.allCases,
                    selection: Binding(get: { preferences.channel }, set: { preferences.setChannel($0) }),
                    title: { L10n.t("settings.update.channels.\($0.rawValue)") })
            }
            if preferences.canCheckForUpdates {
                TourSwitch(
                    title: L10n.t("onboarding.tour.ready.checks"),
                    isOn: Binding(
                        get: { preferences.checksForUpdates }, set: { preferences.setChecksForUpdates($0) }))
            }
        }
    }
}
