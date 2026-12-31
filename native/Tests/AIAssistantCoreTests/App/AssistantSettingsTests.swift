// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): Ported Core tests to the native module and source-mirrored layout. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct AssistantSettingsTests {
    @Test func providersStartSwitchedOnAndTheSwitchPersists() throws {
        let suiteName = "assistant-provider-switch-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        #expect(ProviderKind.allCases.allSatisfy { settings.isEnabled($0) })
        settings.setEnabled(false, for: .codex)
        #expect(!AssistantSettings(defaults: defaults).isEnabled(.codex))
        #expect(!ProviderRegistry(settings: settings).availableProviders.contains(.codex))
        settings.setEnabled(true, for: .codex)
        #expect(AssistantSettings(defaults: defaults).isEnabled(.codex))
    }

    @Test func theDefaultMovesToAProviderThatIsOn() throws {
        let suiteName = "assistant-provider-default-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        #expect(settings.defaultProvider == .claude)
        settings.setEnabled(false, for: .claude)
        #expect(settings.defaultProvider == .codex)
        settings.setEnabled(false, for: .codex)
        settings.setEnabled(false, for: .appleIntelligence)
        // With none left it stays, and the first one switched on takes over.
        #expect(settings.defaultProvider == .appleIntelligence)
        settings.setEnabled(true, for: .claude)
        #expect(settings.defaultProvider == .claude)
    }

    @Test func modelsOfAProviderSwitchedOffAreHiddenAndKeepTheirPlace() throws {
        let suiteName = "assistant-provider-models-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        let pins = [
            ModelPin(provider: .claude, modelID: "opus"), ModelPin(provider: .codex, modelID: "default"),
            ModelPin(provider: .claude, modelID: "haiku"),
        ]
        pins.forEach(settings.addToModelList)
        settings.setEnabled(false, for: .codex)
        #expect(settings.enabledModelList == [pins[0], pins[2]])
        settings.setEnabled(true, for: .codex)
        #expect(settings.enabledModelList == pins)
    }

    @Test func approvalDetailPreferencePersists() throws {
        let suiteName = "assistant-lab-approval-detail-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        #expect(settings.approvalDetail == .standard)
        settings.approvalDetail = .detailed
        #expect(AssistantSettings(defaults: defaults).approvalDetail == .detailed)
    }

    @Test func markStyleStartsColouredAndPersists() throws {
        let suiteName = "assistant-mark-style-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        #expect(settings.markStyle == .gradient)
        settings.markStyle = .raised
        #expect(AssistantSettings(defaults: defaults).markStyle == .raised)
        #expect(defaults.string(forKey: "assistant.markStyle") == "raised")
    }

    @Test func placementDefaultAndToolPermissionOverridesPersistUnderAssistantKeys() throws {
        let suiteName = "assistant-settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AssistantSettings(defaults: defaults)
        #expect(settings.placementDefault == .panel)
        #expect(settings.permission(for: "stop_server") == .alwaysConfirm)

        settings.placementDefault = .window
        settings.setPermission(.auto, for: "stop_server")
        settings.setPermission(.forbidden, for: "mcp__mcvector__send_command")

        let reloaded = AssistantSettings(defaults: defaults)
        #expect(reloaded.placementDefault == .window)
        #expect(defaults.string(forKey: "assistant.placementDefault") == "window")
        #expect(reloaded.permission(for: "stop_server") == .auto)
        #expect(reloaded.permission(for: "mcp__mcvector__send_command") == .forbidden)
        #expect(reloaded.permission(for: "get_server_properties") == .auto)

        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("assistant.") }
        #expect(keys.contains("assistant.toolPermissions"))
    }
}
