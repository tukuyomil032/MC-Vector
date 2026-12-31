// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("SettingsNavigation")
struct SettingsNavigationTests {
    static let allPages = SettingsSection.allCases.flatMap(\.pages)

    // MARK: Sections and pages

    /// The AI assistant's General, Models and Permissions open from its hub page, not the sidebar.
    @Test func theAppSectionListsItsPanesInOneGroup() {
        #expect(
            SettingsSection.app.pageGroups == [[.general, .java, .editor, .assistant, .about].map(SettingsPage.app)])
        // About opens first, though it is the last one in the list.
        #expect(SettingsSection.app.firstPage == .app(.about))
    }

    @Test func theServerSectionListsServerPagesThenProperties() {
        let groups = SettingsSection.server.pageGroups
        #expect(groups.count == 2)
        #expect(groups[0] == ServerPage.allCases.map(SettingsPage.server))
        #expect(groups[1] == PropertiesGroup.allCases.map(SettingsPage.properties))
        #expect(SettingsSection.server.firstPage == .server(ServerPage.allCases[0]))
    }

    @Test(arguments: SettingsSection.allCases)
    func sectionsHaveTitlesSymbolsAndTints(section: SettingsSection) {
        #expect(StringCatalog.entries[section.titleKey] != nil, "\(section.titleKey)")
        #expect(NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil) != nil)
    }

    @Test func pageIDsAreUniqueAndRoundTrip() {
        let ids = Self.allPages.map(\.id)
        #expect(Set(ids).count == ids.count)
        for page in Self.allPages {
            #expect(SettingsPage(id: page.id) == page)
        }
        #expect(SettingsPage(id: "app-nothing") == nil)
    }

    @Test(arguments: allPages)
    func everyPageHasATranslatedTitleAndARealSymbol(page: SettingsPage) {
        let key =
            switch page {
            case .app(let pane): pane.titleKey
            case .server(let server): server.titleKey
            case .properties(let group): group.titleKey
            }
        #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        #expect(page.title == L10n.t(key))
        #expect(NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil) != nil, "\(page.symbol)")
    }

    @Test(arguments: allPages)
    func pagesBelongToTheirSectionAndOnlyServerPagesNeedAServer(page: SettingsPage) {
        #expect(page.section.pages.contains(page))
        #expect(page.needsServer == (page.section == .server))
    }

    @Test func idsNameTheirKind() {
        #expect(SettingsPage.app(.java).id == "app-java")
        #expect(SettingsPage.properties(.game).id == "properties-game")
    }

    // MARK: History

    @Test func anEmptyHistoryCannotMove() {
        var history = PageHistory()
        #expect(history.current == nil)
        #expect(!history.canGoBack)
        #expect(!history.canGoForward)
        #expect(history.back() == nil)
        #expect(history.forward() == nil)
    }

    @Test func visitingThenGoingBackAndForward() {
        var history = PageHistory()
        history.visit(.app(.general))
        history.visit(.app(.java))
        history.visit(.app(.editor))
        #expect(history.back() == .app(.java))
        #expect(history.back() == .app(.general))
        #expect(history.back() == nil)
        #expect(history.forward() == .app(.java))
        #expect(history.canGoForward)
    }

    @Test func visitingAfterGoingBackDropsTheForwardPages() {
        var history = PageHistory()
        history.visit(.app(.general))
        history.visit(.app(.java))
        _ = history.back()
        history.visit(.app(.about))
        #expect(history.pages == [.app(.general), .app(.about)])
        #expect(!history.canGoForward)
    }

    @Test func visitingTheCurrentPageAgainAddsNothing() {
        var history = PageHistory()
        history.visit(.app(.general))
        history.visit(.app(.general))
        #expect(history.pages.count == 1)
    }

    // MARK: Requests and tints

    @Test func everyRequestIsDistinct() {
        let first = SettingsRequest(serverID: "a", page: .app(.general))
        let second = SettingsRequest(serverID: "a", page: .app(.general))
        #expect(first != second)
    }
}
