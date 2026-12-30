// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// Settings search without a server's properties. The test bundle has no
/// strings, so titles are their keys and queries search the keys.
@Suite("SettingsSearch")
@MainActor
struct SettingsSearchTests {
    @Test(arguments: AppPane.allCases)
    func everyRowKeyIsTranslated(pane: AppPane) {
        for (section, rows) in SettingsSearch.rows(of: pane) {
            #expect(StringCatalog.entries[section] != nil, "\(section)")
            for row in rows {
                #expect(StringCatalog.entries[row] != nil, "\(row)")
            }
        }
    }

    /// Updates and the guides are on About, so searching for them lands there.
    @Test func aboutHoldsTheGuidesAndTheUpdateRows() {
        let rows = SettingsSearch.rows(of: .about).flatMap(\.rows)
        let tour = OnboardingRules.supportsTour ? ["native.settings.welcomeTour"] : []
        #expect(
            rows == tour + [
                "native.settings.setupGuide", "settings.update.checkButton", "settings.update.channelLabel",
            ])
        #expect(Set(rows).isDisjoint(with: SettingsSearch.rows(of: .general).flatMap(\.rows)))
    }

    @Test func entriesCoverEveryAppRowAndEveryServerPageRow() {
        let entries = SettingsSearch.entries(properties: nil)
        let appRows = AppPane.allCases.flatMap { SettingsSearch.rows(of: $0).flatMap(\.rows) }
        #expect(entries.filter { $0.page.section == .app }.count == appRows.count)
        #expect(entries.contains { $0.page.section == .server })
        #expect(!entries.contains { if case .properties = $0.page { true } else { false } })
    }

    @Test func entryIDsAreUnique() {
        let ids = SettingsSearch.entries(properties: nil).map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func anEmptyQueryFindsNothing() {
        #expect(SettingsSearch.search("", properties: nil, hasServer: true).isEmpty)
        #expect(SettingsSearch.search("  \n", properties: nil, hasServer: true).isEmpty)
    }

    @Test func aRowTitleFindsItsPage() throws {
        let groups = SettingsSearch.search("native.settings.editor.fontsize", properties: nil, hasServer: false)
        let editor = try #require(groups.first { $0.page == .app(.editor) })
        #expect(editor.entries.map(\.title) == [L10n.t("native.settings.editor.fontSize")])
    }

    @Test func aSectionTitleFindsItsRows() throws {
        let groups = SettingsSearch.search("native.settings.editor.suggestions", properties: nil, hasServer: false)
        let editor = try #require(groups.first { $0.page == .app(.editor) })
        #expect(editor.entries.count == 2)
    }

    @Test func searchIgnoresCaseAndOuterSpaces() {
        let lower = SettingsSearch.search("native.settings.java", properties: nil, hasServer: false)
        let upper = SettingsSearch.search("  NATIVE.SETTINGS.JAVA ", properties: nil, hasServer: false)
        #expect(lower.map(\.id) == upper.map(\.id))
        #expect(!lower.isEmpty)
    }

    @Test func serverPagesNeedAServer() {
        let query = "native.settings.serversection"
        let withServer = SettingsSearch.search(query, properties: nil, hasServer: true)
        let without = SettingsSearch.search(query, properties: nil, hasServer: false)
        #expect(withServer.contains { $0.page.needsServer })
        #expect(!without.contains { $0.page.needsServer })
    }

    @Test func aPageTitleMatchShowsThePageEvenWithoutRows() {
        let groups = SettingsSearch.search(AppPane.about.titleKey, properties: nil, hasServer: false)
        #expect(groups.contains { $0.page == .app(.about) && $0.entries.isEmpty })
    }

    @Test func resultsFollowSidebarOrder() {
        let groups = SettingsSearch.search("native.settings", properties: nil, hasServer: true)
        let order = SettingsSection.allCases.flatMap(\.pages).map(\.id)
        let indices = groups.map { order.firstIndex(of: $0.id) ?? -1 }
        #expect(indices == indices.sorted())
    }

    @Test func nothingMatchingFindsNothing() {
        #expect(SettingsSearch.search("zzzz-nothing", properties: nil, hasServer: true).isEmpty)
    }
}
