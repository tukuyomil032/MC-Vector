// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import FilesKit
import GlassKit
import MCVectorCore
import SwiftUI

/// Loads the shared settings once per page and saves each change immediately,
/// reverting the control when saving fails (React SettingsWindow behavior).
@MainActor
@Observable
private final class AppSettingsModel {
    var settings = AppSettings(locale: nil, updateChannel: "stable", allowUnverifiedPluginDownloads: false)
    var error: CoreError?

    init() {
        do { settings = try CoreClient.appSettings() } catch { self.error = error }
    }
}

/// App › General: appearance, updates and plugin download security, the
/// settings React's SettingsWindow holds, plus the Native display choices.
struct AppGeneralPane: View {
    @State private var model = AppSettingsModel()
    @AppStorage(BackupsLayout.storageKey) private var backupsLayout: BackupsLayout = .cards
    @AppStorage(PluginsPaging.storageKey) private var pluginsPaging: PluginsPaging = .infinite
    @AppStorage(FilesPreferences().fileIconStyleKey) private var fileIconStyle = FileIconStyle.color
    @AppStorage(FilesPreferences().folderIconStyleKey) private var folderIconStyle = FileIconStyle.color
    @AppStorage(FilesPreferences().defaultViewKey) private var filesViewMode = FilesViewMode.list
    @AppStorage(FilesPreferences().showsHiddenKey) private var showsHiddenFiles = false
    @AppStorage(MCVectorApp.glassHapticsKey) private var glassHaptics = false
    @AppStorage(PluginsHeaderLayout.storageKey) private var pluginsHeader = PluginsHeaderLayout.fallback
    /// The screen the preview shows: the one whose look was last pointed at or changed.
    @State private var previewScreen = PreviewScreen.backups

    private var looks: PreviewLooks {
        PreviewLooks(
            backupsLayout: backupsLayout, pluginsPaging: pluginsPaging, pluginsHeader: pluginsHeader,
            filesViewMode: filesViewMode, fileIcons: fileIconStyle, folderIcons: folderIconStyle)
    }

    var body: some View {
        Form {
            SettingsPreviewSection {
                AppWindowPreview(screen: previewScreen, looks: looks)
            }
            Section(L10n.t("native.settings.section.appearance")) {
                SettingsRow(key: "settings.language.label") {
                    Picker(L10n.t("settings.language.label"), selection: language) {
                        Text(L10n.t("settings.language.options.en")).tag("en")
                        Text(L10n.t("settings.language.options.ja")).tag("ja")
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsRow(key: "native.settings.backupsLayout", alignment: .top) {
                    SettingsVisualPicker(
                        options: BackupsLayout.allCases, selection: $backupsLayout, title: { L10n.t($0.titleKey) },
                        thumbnail: { BackupsLayoutThumbnail(layout: $0) })
                }
                .previews(.backups, in: $previewScreen)
                SettingsRow(key: "native.settings.pluginsHeader", alignment: .top) {
                    SettingsVisualPicker(
                        options: PluginsHeaderLayout.allCases, selection: $pluginsHeader,
                        title: { L10n.t($0.titleKey) }, thumbnail: { PluginsHeaderThumbnail(layout: $0) })
                }
                .previews(.plugins, in: $previewScreen)
                SettingsRow(key: "native.settings.pluginsPaging", alignment: .top) {
                    SettingsVisualPicker(
                        options: PluginsPaging.allCases, selection: $pluginsPaging, title: { L10n.t($0.titleKey) },
                        thumbnail: { PluginsPagingThumbnail(paging: $0) })
                }
                .previews(.plugins, in: $previewScreen)
                SettingsRow(key: "native.settings.fileIcons.files", alignment: .top) {
                    SettingsVisualPicker(
                        options: FileIconStyle.allCases, selection: $fileIconStyle, title: { L10n.t($0.titleKey) },
                        thumbnail: { FileIconStyleThumbnail(style: $0, isDirectory: false) })
                }
                .previews(.files, in: $previewScreen)
                SettingsRow(key: "native.settings.fileIcons.folders", alignment: .top) {
                    SettingsVisualPicker(
                        options: FileIconStyle.allCases, selection: $folderIconStyle, title: { L10n.t($0.titleKey) },
                        thumbnail: { FileIconStyleThumbnail(style: $0, isDirectory: true) })
                }
                .previews(.files, in: $previewScreen)
                SettingsRow(key: "native.settings.filesView", alignment: .top) {
                    SettingsVisualPicker(
                        options: FilesViewMode.allCases, selection: $filesViewMode,
                        size: CGSize(width: 70, height: 50), title: { L10n.t($0.titleKey) },
                        thumbnail: { FilesViewModeThumbnail(mode: $0) })
                }
                .previews(.files, in: $previewScreen)
            }
            .onChange(of: backupsLayout) { previewScreen = .backups }
            .onChange(of: pluginsHeader) { previewScreen = .plugins }
            .onChange(of: pluginsPaging) { previewScreen = .plugins }
            .onChange(of: fileIconStyle) { previewScreen = .files }
            .onChange(of: folderIconStyle) { previewScreen = .files }
            .onChange(of: filesViewMode) { previewScreen = .files }
            Section {
                SettingsRow(key: "native.files.showHidden") {
                    Toggle(L10n.t("native.files.showHidden"), isOn: $showsHiddenFiles)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                // Off by default: only Force Touch trackpads feel it.
                SettingsRow(key: "native.settings.glassHaptics") {
                    Toggle(L10n.t("native.settings.glassHaptics"), isOn: $glassHaptics)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
            // Updates live on the About page (Snapzy's layout).
            Section(L10n.t("settings.security.title")) {
                SettingsRow(
                    key: "settings.security.label",
                    note: Self.securityNoteKey(allowUnverified: model.settings.allowUnverifiedPluginDownloads).map {
                        L10n.t($0)
                    }
                ) {
                    Toggle(L10n.t("settings.security.label"), isOn: allowUnverified)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
        .formStyle(.grouped)
        .settingsErrorAlert($model.error)
    }

    /// The note under the channel picker: a beta build may be unstable. Nil for stable.
    nonisolated static func channelNoteKey(_ channel: String) -> String? {
        channel == "beta" ? "native.settings.betaWarning" : nil
    }

    /// The note under the unverified-downloads switch, shown only while it is on.
    nonisolated static func securityNoteKey(allowUnverified: Bool) -> String? {
        allowUnverified ? "settings.security.warning" : nil
    }

    /// The language the picker shows: the stored one, or the app's current language.
    nonisolated static func shownLanguage(stored: String?, current: String) -> String {
        stored ?? current
    }

    // MARK: Bindings that save at once

    private var language: Binding<String> {
        Binding(
            get: { Self.shownLanguage(stored: model.settings.locale, current: L10n.language) },
            set: { newValue in
                do throws(CoreError) {
                    try CoreClient.setLocale(newValue)
                    model.settings.locale = newValue
                    L10n.configure(locale: newValue)
                } catch {
                    model.error = error
                }
            })
    }

    private var updateChannel: Binding<String> {
        Binding(
            get: { model.settings.updateChannel },
            set: { newValue in
                do throws(CoreError) {
                    try CoreClient.setUpdateChannel(newValue)
                    withAnimation(Motion.snappy) { model.settings.updateChannel = newValue }
                } catch {
                    model.error = error
                }
            })
    }

    private var allowUnverified: Binding<Bool> {
        Binding(
            get: { model.settings.allowUnverifiedPluginDownloads },
            set: { newValue in
                do throws(CoreError) {
                    try CoreClient.setAllowUnverifiedPluginDownloads(newValue)
                    withAnimation(Motion.snappy) { model.settings.allowUnverifiedPluginDownloads = newValue }
                } catch {
                    model.error = error
                }
            })
    }
}

/// App › About, shaped like Snapzy's: the icon, name and version on top,
/// then who made it and where to get help.
struct AboutPane: View {
    @Environment(AppState.self) private var app
    @Environment(AppUpdater.self) private var updater
    @Environment(AssistantPresentation.self) private var assistant
    @Environment(OnboardingCoordinator.self) private var onboarding
    @Environment(ServerRuntime.self) private var runtime
    @Environment(\.openWindow) private var openWindow

    private static let heroID = "about.hero"

    private var version: String {
        let info = Bundle.main.infoDictionary
        return Self.versionText(
            short: info?["CFBundleShortVersionString"] as? String, build: info?["CFBundleVersion"] as? String)
    }

    /// "MC-Vector Native <version> (<build>)"; a part the bundle lacks shows as a dash.
    nonisolated static func versionText(short: String?, build: String?) -> String {
        "MC-Vector Native \(short ?? "–") (\(build ?? "–"))"
    }

    var body: some View {
        ScrollViewReader { proxy in
            form
                // The welcome tour ends on the icon at the top.
                .onChange(of: onboarding.isLanding) { _, lands in
                    if lands { proxy.scrollTo(Self.heroID, anchor: .top) }
                }
        }
    }

    /// The guide is in the main window, which may be closed.
    private func startGuide() {
        openWindow(id: "main")
        onboarding.guide.start(app: app, runtime: runtime)
    }

    private var form: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 112, height: 112)
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                        .opacity(onboarding.hidesLandingIcon ? 0 : 1)
                        .background { TourLandingAnchor(onboarding: onboarding) }
                    Text(verbatim: "MC-Vector")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(L10n.t("native.settings.tagline"))
                        .foregroundStyle(.secondary)
                    Text(verbatim: Self.versionLine(version, checked: updater.relativeLastCheck()))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .contentTransition(.opacity)
                        .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .id(Self.heroID)
            }
            Section(L10n.t("native.settings.section.guides")) {
                if OnboardingRules.supportsTour {
                    SettingsRow(key: "native.settings.welcomeTour") {
                        Button(L10n.t("native.settings.welcomeTour.play")) {
                            onboarding.showTour(
                                hasServers: app.mayHaveServers, updater: updater, assistant: assistant,
                                startGuide: startGuide, openAbout: { app.openSettings(.app(.about)) })
                        }
                    }
                }
                SettingsRow(key: "native.settings.setupGuide") {
                    Button(L10n.t("native.settings.setupGuide.start"), action: startGuide)
                }
            }
            Section {
                LabeledContent(L10n.t("native.settings.author")) { Text(verbatim: "tukuyomi032") }
                LabeledContent(L10n.t("native.settings.license")) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(verbatim: "GPL-3.0-or-later")
                        Text(L10n.t("native.settings.license.assistant"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                // Required attribution (AGPLv3 section 7 terms of the assistant's Droppy Code origin).
                LabeledContent(L10n.t("native.settings.assistantCredit")) {
                    VStack(alignment: .trailing, spacing: 2) {
                        AboutLink(
                            title: "Droppy Code by Jordy Spruit (Droppy)", url: "https://getdroppycode.app")
                        Text(L10n.t("native.settings.assistantCredit.modified"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            UpdateCheckSection()
            Section {
                LabeledContent(L10n.t("native.settings.support")) {
                    VStack(alignment: .trailing, spacing: 10) {
                        AboutLink(title: "GitHub", url: "https://github.com/tukuyomil032/MC-Vector")
                        AboutLink(
                            title: L10n.t("native.settings.reportIssue"),
                            url: "https://github.com/tukuyomil032/MC-Vector/issues")
                        if let notices = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") {
                            Button {
                                NSWorkspace.shared.open(notices)
                            } label: {
                                Label(L10n.t("native.settings.thirdPartyNotices"), systemImage: "arrow.up.right")
                                    .labelStyle(TrailingIconLabelStyle())
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    updater.checkForUpdates()
                } label: {
                    if updater.isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L10n.t("settings.update.checkButton"), systemImage: "arrow.down.circle")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .glassButtonStyle(prominent: true)
                .disabled(!updater.canCheck || updater.isChecking)
                .help(updater.canCheck ? "" : L10n.t("native.settings.updatesUnavailable"))
            }
        }
    }

    /// "MC-Vector Native 0.1.0 (1339) · Checked 2 hours ago" once a check has run.
    nonisolated static func versionLine(_ version: String, checked: String?) -> String {
        guard let checked, !checked.isEmpty else { return version }
        return "\(version) · \(checked)"
    }
}

/// About › Update check: the channel and whether Sparkle checks on its own.
struct UpdateCheckSection: View {
    @Environment(AppUpdater.self) private var updater

    var body: some View {
        Section(L10n.t("native.settings.updateCheck")) {
            SettingsRow(
                key: "settings.update.channelLabel",
                note: AppGeneralPane.channelNoteKey(updater.channel.rawValue).map { L10n.t($0) }
            ) {
                Picker(L10n.t("settings.update.channelLabel"), selection: channel) {
                    ForEach(UpdateChannel.allCases) { channel in
                        Text(L10n.t("settings.update.channels.\(channel.rawValue)")).tag(channel)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            Toggle(L10n.t("native.settings.automaticUpdateChecks"), isOn: automaticChecks)
                .disabled(!updater.canCheck)
                .help(updater.canCheck ? "" : L10n.t("native.settings.updatesUnavailable"))
        }
    }

    private var channel: Binding<UpdateChannel> {
        Binding(
            get: { updater.channel },
            set: { value in withAnimation(Motion.snappy) { updater.channel = value } })
    }

    private var automaticChecks: Binding<Bool> {
        Binding(
            get: { updater.automaticallyChecksForUpdates },
            set: { updater.setAutomaticallyChecksForUpdates($0) })
    }
}

private struct AboutLink: View {
    let title: String
    let url: String

    var body: some View {
        if let destination = URL(string: url) {
            Link(destination: destination) {
                Label(title, systemImage: "arrow.up.right").labelStyle(TrailingIconLabelStyle())
            }
        }
    }
}

/// Title first, then a small icon (Snapzy's "GitHub ↗").
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.caption.weight(.semibold))
        }
    }
}

extension View {
    /// A failed save is shown as an alert; the control keeps the stored value.
    fileprivate func settingsErrorAlert(_ error: Binding<CoreError?>) -> some View {
        alert(
            L10n.t("native.settings.saveFailed"),
            isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } }),
            presenting: error.wrappedValue
        ) { _ in
            Button(L10n.t("common.close")) { error.wrappedValue = nil }
        } message: { error in
            Text(error.uiText)
        }
    }
}
