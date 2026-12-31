// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import FilesKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@MainActor
@Suite("Tour preferences")
struct TourPreferencesTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "tour-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test("A choice is saved under the key the Settings window reads")
    func saves() throws {
        try withDefaults { defaults in
            var allowed: [Bool] = []
            let store = TourPreferences.Store(
                defaults: defaults, allowsUnverified: { () throws(CoreError) in false },
                setAllowsUnverified: { (allows) throws(CoreError) in allowed.append(allows) })
            let preferences = TourPreferences(store: store)
            preferences.pluginsHeader = .field
            preferences.pluginsPaging = .pages
            preferences.setAllowsUnverified(true)
            #expect(defaults.string(forKey: PluginsHeaderLayout.storageKey) == "field")
            #expect(defaults.string(forKey: PluginsPaging.storageKey) == "pages")
            #expect(allowed == [true])
            #expect(preferences.allowsUnverified)
        }
    }

    @Test("The tour starts from what is saved already")
    func reads() throws {
        try withDefaults { defaults in
            defaults.set("field", forKey: PluginsHeaderLayout.storageKey)
            defaults.set("pages", forKey: PluginsPaging.storageKey)
            let preferences = TourPreferences(
                store: .init(
                    defaults: defaults, allowsUnverified: { () throws(CoreError) in true },
                    setAllowsUnverified: { (_) throws(CoreError) in }))
            #expect(preferences.pluginsHeader == .field)
            #expect(preferences.pluginsPaging == .pages)
            #expect(preferences.allowsUnverified)
        }
    }

    private func store(_ defaults: UserDefaults) -> TourPreferences.Store {
        .init(
            defaults: defaults, allowsUnverified: { () throws(CoreError) in false },
            setAllowsUnverified: { (_) throws(CoreError) in })
    }

    @Test("The choices about files and backups go where those screens read them")
    func savesFilesAndBackups() throws {
        try withDefaults { defaults in
            let preferences = TourPreferences(store: store(defaults))
            preferences.filesView = .columns
            preferences.fileIcons = .simple
            preferences.showsHiddenFiles = true
            preferences.backupsLayout = .table
            let keys = FilesPreferences()
            #expect(defaults.string(forKey: keys.defaultViewKey) == FilesViewMode.columns.rawValue)
            #expect(defaults.string(forKey: keys.fileIconStyleKey) == FileIconStyle.simple.rawValue)
            #expect(defaults.bool(forKey: keys.showsHiddenKey))
            #expect(defaults.string(forKey: BackupsLayout.storageKey) == BackupsLayout.table.rawValue)
        }
    }

    @Test("Update choices go to the updater; a build without one offers no check")
    func updates() throws {
        try withDefaults { defaults in
            #expect(!TourPreferences(store: store(defaults)).canCheckForUpdates)
            var channel = UpdateChannel.stable
            var checks = true
            var store = store(defaults)
            store.setChannel = { channel = $0 }
            store.checksForUpdates = { checks }
            store.setChecksForUpdates = { checks = $0 }
            let preferences = TourPreferences(store: store)
            #expect(preferences.canCheckForUpdates && preferences.checksForUpdates)
            preferences.setChannel(.beta)
            preferences.setChecksForUpdates(false)
            #expect(channel == .beta && preferences.channel == .beta)
            #expect(!checks && !preferences.checksForUpdates)
        }
    }

    @Test("Switching every AI off leaves none; one that cannot run here cannot be chosen")
    func providers() throws {
        try withDefaults { defaults in
            let preferences = TourPreferences(store: store(defaults))
            #expect(preferences.hasAI)
            for provider in ProviderKind.allCases where preferences.uses(provider) { preferences.toggle(provider) }
            #expect(!preferences.hasAI)
            for provider in ProviderKind.allCases where !preferences.canChoose(provider) {
                let before = preferences.assistant.settings.isEnabled(provider)
                preferences.toggle(provider)
                #expect(preferences.assistant.settings.isEnabled(provider) == before)
            }
            #expect(!TourPreferences(store: store(defaults)).hasAI)
        }
    }

    @Test("A switch that could not be saved stays as it was and says so")
    func failure() throws {
        try withDefaults { defaults in
            let preferences = TourPreferences(
                store: .init(
                    defaults: defaults, allowsUnverified: { () throws(CoreError) in false },
                    setAllowsUnverified: { (_) throws(CoreError) in
                        throw CoreError(code: "config.write", message: "read-only", retryable: false)
                    }))
            preferences.setAllowsUnverified(true)
            #expect(!preferences.allowsUnverified)
            #expect(preferences.error != nil)
        }
    }

    @Test("Without a store, choices change on screen only")
    func playground() {
        let before = UserDefaults.standard.string(forKey: PluginsHeaderLayout.storageKey)
        let preferences = TourPreferences(store: nil)
        preferences.pluginsHeader = .field
        preferences.setAllowsUnverified(true)
        #expect(preferences.pluginsHeader == .field)
        #expect(preferences.allowsUnverified)
        #expect(UserDefaults.standard.string(forKey: PluginsHeaderLayout.storageKey) == before)
    }
}
