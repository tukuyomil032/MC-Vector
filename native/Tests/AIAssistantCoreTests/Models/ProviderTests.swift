// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing

@testable import AIAssistantCore

struct ProviderTests {
    @Test func providerIdentityAndCapabilities() {
        let codex = ProviderKind.codex
        let claude = ProviderKind.claude
        let apple = ProviderKind.appleIntelligence

        #expect(Set(ProviderKind.allCases) == Set([codex, claude, apple]))
        #expect(codex.displayName == "Codex")
        #expect(claude.displayName == "Claude")
        #expect(apple.displayName == "Apple Intelligence")
        #expect(apple.rawValue == "apple")
        #expect(apple.iconName == "provider-apple")
        #expect(apple.executableName == nil)
        #expect(apple.loginCommand == nil)
        #expect(apple.installURL == nil)
        #expect(apple.supportsRewind)
        #expect(!apple.usesExecutable)
        #expect(!apple.supportsModels)
        #expect(!apple.supportsEffort)
        #expect(!apple.supportsFastMode)
        #expect(!apple.supportsPlanMode)
        #expect(!apple.supportsSandbox)
        #expect(!apple.supportsImages)
        #expect(!apple.requiresSignIn)
        for provider in [codex, claude] {
            #expect(provider.executableName == provider.rawValue)
            #expect(provider.loginCommand != nil)
            #expect(provider.installURL != nil)
            #expect(provider.usesExecutable)
            #expect(provider.supportsModels)
            #expect(provider.supportsEffort)
            #expect(provider.supportsFastMode)
            #expect(provider.supportsPlanMode)
            #expect(provider.supportsSandbox)
            #expect(provider.supportsImages)
            #expect(provider.requiresSignIn)
        }
    }

    @Test(arguments: ["claude", "codex"])
    @MainActor func decodesLegacyThreadAndProviderSettings(rawValue: String) throws {
        let threadJSON = """
            {"id":"12345678-1234-1234-1234-123456789ABC","title":"Old thread","provider":"\(rawValue)","model":"default"}
            """
        let thread = try JSONDecoder().decode(ChatThread.self, from: Data(threadJSON.utf8))
        #expect(thread.provider.rawValue == rawValue)
        #expect(thread.model == "default")

        let suite = "provider-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(rawValue, forKey: "assistant.defaultProvider")
        defaults.set(
            Data("[{\"provider\":\"\(rawValue)\",\"modelID\":\"default\"}]".utf8),
            forKey: "assistant.models")
        let settings = AssistantSettings(defaults: defaults)
        #expect(settings.defaultProvider == thread.provider)
        #expect(settings.modelList == [ModelPin(provider: thread.provider, modelID: "default")])
    }
}
