// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("GeneralSettingsPages")
@MainActor
struct GeneralSettingsPagesTests {
    private func runtime(_ major: UInt32, version: String?, origin: JavaRuntimeOrigin) -> JavaRuntimeRecord {
        JavaRuntimeRecord(
            major: major, version: version, name: "Java \(major)", path: "/java/\(major)", executable: "/java/bin/java",
            vendor: nil, origin: origin, available: true)
    }

    // MARK: Java

    @Test func aRuntimeShowsItsMajorVersionAndOrigin() {
        let label = GeneralSettingsRules.runtimeLabel(runtime(21, version: "21.0.4", origin: .managed))
        #expect(
            label
                == [
                    L10n.t("javaManager.versionTitle", ["version": 21]), "21.0.4", L10n.t("native.java.managed"),
                ].joined(separator: " · "))
    }

    @Test func aRuntimeWithoutAFullVersionLeavesItOut() {
        let label = GeneralSettingsRules.runtimeLabel(runtime(17, version: nil, origin: .custom))
        #expect(label.components(separatedBy: " · ").count == 2)
        #expect(label.hasSuffix(L10n.t("native.java.custom")))
    }

    @Test func automaticSaysWhichJavaTheNextStartUses() {
        #expect(
            GeneralSettingsRules.javaCaption(
                .installed(path: "/j", major: 21, version: nil, origin: .managed, reason: .exact))
                == L10n.t("native.serverSettings.javaAutoInstalled", ["major": 21]))
        #expect(
            GeneralSettingsRules.javaCaption(.system(major: 17))
                == L10n.t("native.serverSettings.javaAutoSystemMajor", ["major": 17]))
        #expect(
            GeneralSettingsRules.javaCaption(.system(major: nil)) == L10n.t("native.serverSettings.javaAutoSystem"))
        #expect(
            GeneralSettingsRules.javaCaption(.missing(required: 21, systemMajor: 17))
                == L10n.t("native.serverSettings.javaAutoMissing", ["major": 21]))
    }

    @Test func anExplicitChoiceHasNoCaption() {
        #expect(GeneralSettingsRules.javaCaption(.explicit(path: "/j")) == nil)
        #expect(GeneralSettingsRules.javaCaption(.systemDefault) == nil)
    }

    // MARK: Categories and presets

    @Test func everyCategoryAndRowIsTranslated() {
        for category in GeneralSettingsCategory.allCases {
            #expect(StringCatalog.entries[category.titleKey] != nil, "\(category.titleKey)")
            for (_, rows) in category.sections {
                for row in rows {
                    #expect(StringCatalog.entries[row] != nil, "\(row)")
                }
            }
        }
    }

    @Test func sectionIDsAreUniqueAcrossCategories() {
        let ids = GeneralSettingsCategory.allCases.flatMap { $0.sections.map(\.id) }
        #expect(Set(ids).count == ids.count)
    }

    @Test func presetsAreDistinctAndTranslated() {
        #expect(Set(JvmPreset.allCases.map(\.args)).count == JvmPreset.allCases.count)
        for preset in JvmPreset.allCases {
            #expect(StringCatalog.entries[preset.labelKey] != nil, "\(preset.labelKey)")
            #expect(preset.args.hasPrefix("-XX:"))
        }
    }
}
