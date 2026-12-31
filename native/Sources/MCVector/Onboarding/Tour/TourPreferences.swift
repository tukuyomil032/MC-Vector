// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import FilesKit
import MCVectorCore
import SwiftUI

/// The app's settings the tour offers. Each choice is saved as it is made, under the same key as
/// in Settings; without a store (the UI Playground) nothing in the app changes for good.
@MainActor
@Observable
final class TourPreferences {
    /// Where the choices go: the app's defaults, the shared config file and the updater.
    struct Store {
        var defaults: UserDefaults
        var allowsUnverified: () throws(CoreError) -> Bool
        var setAllowsUnverified: (Bool) throws(CoreError) -> Void
        var setLanguage: (String) throws(CoreError) -> Void = { (_) throws(CoreError) in }
        var channel: @MainActor () -> UpdateChannel = { .stable }
        var setChannel: @MainActor (UpdateChannel) -> Void = { _ in }
        /// Nil while this build cannot update itself.
        var checksForUpdates: @MainActor () -> Bool? = { nil }
        var setChecksForUpdates: @MainActor (Bool) -> Void = { _ in }

        static func app(updater: AppUpdater) -> Store {
            Store(
                defaults: .standard,
                allowsUnverified: { () throws(CoreError) in
                    try CoreClient.appSettings().allowUnverifiedPluginDownloads
                },
                setAllowsUnverified: { (allows) throws(CoreError) in
                    try CoreClient.setAllowUnverifiedPluginDownloads(allows)
                },
                setLanguage: { (language) throws(CoreError) in try CoreClient.setLocale(language) },
                channel: { updater.channel }, setChannel: { updater.channel = $0 },
                checksForUpdates: { updater.canCheck ? updater.automaticallyChecksForUpdates : nil },
                setChecksForUpdates: { updater.setAutomaticallyChecksForUpdates($0) })
        }
    }

    @ObservationIgnored private let store: Store?
    /// The last choice that could not be saved.
    private(set) var error: CoreError?

    /// The editor's own settings.
    let editor: EditorSettings
    /// The assistant's settings and what is known about each AI.
    let assistant: AssistantModel

    var pluginsHeader: PluginsHeaderLayout {
        didSet { store?.defaults.set(pluginsHeader.rawValue, forKey: PluginsHeaderLayout.storageKey) }
    }
    var pluginsPaging: PluginsPaging {
        didSet { store?.defaults.set(pluginsPaging.rawValue, forKey: PluginsPaging.storageKey) }
    }
    var filesView: FilesViewMode {
        didSet { store?.defaults.set(filesView.rawValue, forKey: FilesPreferences().defaultViewKey) }
    }
    var fileIcons: FileIconStyle {
        didSet { store?.defaults.set(fileIcons.rawValue, forKey: FilesPreferences().fileIconStyleKey) }
    }
    var folderIcons: FileIconStyle {
        didSet { store?.defaults.set(folderIcons.rawValue, forKey: FilesPreferences().folderIconStyleKey) }
    }
    var showsHiddenFiles: Bool {
        didSet { store?.defaults.set(showsHiddenFiles, forKey: FilesPreferences().showsHiddenKey) }
    }
    var backupsLayout: BackupsLayout {
        didSet { store?.defaults.set(backupsLayout.rawValue, forKey: BackupsLayout.storageKey) }
    }
    private(set) var allowsUnverified: Bool
    private(set) var channel: UpdateChannel
    private(set) var checksForUpdates: Bool
    /// False when this build cannot update itself.
    let canCheckForUpdates: Bool

    /// `editor` and `assistant` are the app's shared ones; without them the tour reads the store's.
    init(store: Store?, editor: EditorSettings? = nil, assistant: AssistantModel? = nil) {
        self.store = store
        let defaults = store?.defaults ?? Self.scratch()
        self.editor = editor ?? EditorSettings(defaults: defaults)
        self.assistant =
            assistant
            ?? AssistantModel(
                settings: AssistantSettings(defaults: defaults), persistenceEnabled: false, threads: [])
        let saved = { (key: String) in store?.defaults.string(forKey: key) }
        pluginsHeader = saved(PluginsHeaderLayout.storageKey).flatMap(PluginsHeaderLayout.init) ?? .fallback
        pluginsPaging = saved(PluginsPaging.storageKey).flatMap(PluginsPaging.init) ?? .infinite
        filesView = saved(FilesPreferences().defaultViewKey).flatMap(FilesViewMode.init) ?? .list
        fileIcons = saved(FilesPreferences().fileIconStyleKey).flatMap(FileIconStyle.init) ?? .color
        folderIcons = saved(FilesPreferences().folderIconStyleKey).flatMap(FileIconStyle.init) ?? .color
        showsHiddenFiles = store?.defaults.bool(forKey: FilesPreferences().showsHiddenKey) ?? false
        backupsLayout = saved(BackupsLayout.storageKey).flatMap(BackupsLayout.init) ?? .cards
        allowsUnverified = (try? store?.allowsUnverified()) ?? false
        channel = store?.channel() ?? .stable
        let checks = store.map { $0.checksForUpdates() } ?? true
        checksForUpdates = checks ?? false
        canCheckForUpdates = checks != nil
    }

    /// The choices of a tour that is only tried out; forgotten when the next one starts.
    private static func scratch() -> UserDefaults {
        let suite = "com.tukuyomi032.mcvector.tour-preview"
        let defaults = UserDefaults(suiteName: suite) ?? UserDefaults()
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// Stays as it was when the config file cannot be written.
    func setAllowsUnverified(_ allows: Bool) {
        save { () throws(CoreError) in
            try store?.setAllowsUnverified(allows)
            allowsUnverified = allows
        }
    }

    func setLanguage(_ language: String) {
        save { () throws(CoreError) in
            try store?.setLanguage(language)
            L10n.configure(locale: language)
        }
    }

    func setChannel(_ channel: UpdateChannel) {
        store?.setChannel(channel)
        self.channel = channel
    }

    func setChecksForUpdates(_ checks: Bool) {
        store?.setChecksForUpdates(checks)
        checksForUpdates = checks
    }

    private func save(_ change: () throws(CoreError) -> Void) {
        do throws(CoreError) {
            try change()
            error = nil
        } catch {
            self.error = error
        }
    }

    // MARK: AI

    /// An AI that is switched on and that this Mac can run. A missing CLI can still be installed.
    func uses(_ provider: ProviderKind) -> Bool { canChoose(provider) && assistant.settings.isEnabled(provider) }

    func canChoose(_ provider: ProviderKind) -> Bool {
        provider.usesExecutable || assistant.providers.status(provider).isAvailable
    }

    func toggle(_ provider: ProviderKind) {
        guard canChoose(provider) else { return }
        assistant.settings.setEnabled(!assistant.settings.isEnabled(provider), for: provider)
    }

    /// Everything the tour's pages let someone choose, to notice when a choice changes.
    var choices: [String] {
        let settings = assistant.settings
        return [
            L10n.language, pluginsHeader.rawValue, pluginsPaging.rawValue, "\(allowsUnverified)", filesView.rawValue,
            fileIcons.rawValue, folderIcons.rawValue, "\(showsHiddenFiles)", editor.themeID, "\(editor.fontSize)",
            "\(editor.suggestWhileTyping)", backupsLayout.rawValue, settings.placementDefault.rawValue,
            settings.approvalDetail.rawValue, settings.markStyle.rawValue, "\(settings.modelList)", channel.rawValue,
            "\(checksForUpdates)",
        ] + ProviderKind.allCases.map { "\(settings.isEnabled($0))" }
    }

    var hasAI: Bool { ProviderKind.allCases.contains(where: uses) }
}
