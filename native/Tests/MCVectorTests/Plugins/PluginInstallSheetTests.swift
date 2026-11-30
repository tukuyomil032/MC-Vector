// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// PluginInstallSheet's rules: new install or update wording, the dependency
/// line, and the warnings each install policy raises. Pure values, no core.
@Suite("PluginInstallSheet")
struct PluginInstallSheetTests {
    private func artifact(_ title: String, dependency: Bool = false) -> PluginArtifactPreview {
        PluginArtifactPreview(
            id: title, project: .modrinth(projectId: title), title: title, version: "1.0", fileName: "\(title).jar",
            installedFileName: nil, dependency: dependency, verified: true, compatibility: .compatible,
            supportedVersions: ["1.21.10"])
    }

    private let unknownWarning = PluginInstallRules.Warning(
        key: "plugins.browser.installPlanUnknownCompatibility", systemImage: "questionmark.circle")
    private let unverifiedWarning = PluginInstallRules.Warning(
        key: "plugins.browser.installPlanUnverifiedWarning", systemImage: "exclamationmark.shield")

    @Test func aNewInstallAndAnUpdateAreWordedDifferently() {
        #expect(PluginInstallRules.titleKey(isUpdate: false) == "plugins.browser.installPlanConfirmTitle")
        #expect(PluginInstallRules.titleKey(isUpdate: true) == "plugins.browser.dupUpdate")
        #expect(PluginInstallRules.confirmKey(isUpdate: false) == "plugins.browser.installPlanConfirmButton")
        #expect(PluginInstallRules.confirmKey(isUpdate: true) == "plugins.browser.update")
    }

    @Test func dependenciesAreListedOnlyWhenThereAreSome() {
        #expect(PluginInstallRules.dependencyNames([]) == nil)
        #expect(PluginInstallRules.dependencyNames([artifact("Main")]) == nil)
        #expect(PluginInstallRules.dependencyNames([artifact("Main"), artifact("Lib", dependency: true)]) == "Lib")
    }

    @Test func severalDependenciesAreJoinedInOrderAndTheRequestedPluginIsLeftOut() {
        let items = [
            artifact("Alpha", dependency: true), artifact("Main"), artifact("Beta", dependency: true),
        ]
        #expect(PluginInstallRules.dependencyNames(items) == "Alpha, Beta")
    }

    @Test func aConfirmPolicyWarnsAboutEachThingItRaised() {
        let neither = PluginInstallPolicy.confirm(unknownCompatibility: false, unverifiedDownloads: false)
        let unknown = PluginInstallPolicy.confirm(unknownCompatibility: true, unverifiedDownloads: false)
        let unverified = PluginInstallPolicy.confirm(unknownCompatibility: false, unverifiedDownloads: true)
        let both = PluginInstallPolicy.confirm(unknownCompatibility: true, unverifiedDownloads: true)

        #expect(PluginInstallRules.warnings(neither).isEmpty)
        #expect(PluginInstallRules.warnings(unknown) == [unknownWarning])
        #expect(PluginInstallRules.warnings(unverified) == [unverifiedWarning])
        #expect(PluginInstallRules.warnings(both) == [unknownWarning, unverifiedWarning])
    }

    @Test func theOtherPoliciesRaiseNoWarningHere() {
        for policy in [
            PluginInstallPolicy.externalDownload, .incompletePreview, .incompatible, .unverifiedBlocked,
        ] {
            #expect(PluginInstallRules.warnings(policy).isEmpty)
        }
    }

    @Test func everyKeyTheSheetUsesHasJapaneseText() {
        let keys = [
            "plugins.browser.installPlanConfirmTitle", "plugins.browser.dupUpdate", "plugins.browser.dupExistingFile",
            "plugins.browser.installPlanTarget", "plugins.browser.installPlanDependencies",
            "plugins.browser.installPlanUnknownCompatibility", "plugins.browser.installPlanUnverifiedWarning",
            "plugins.browser.installPlanConfirmButton", "plugins.browser.update", "common.cancel",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
