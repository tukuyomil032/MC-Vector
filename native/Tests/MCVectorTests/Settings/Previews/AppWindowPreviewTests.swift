// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("AppWindowPreview")
struct AppWindowPreviewTests {
    @Test(arguments: [PreviewScreen.backups, .plugins, .files])
    func onlyTheShownScreensRowIsPicked(screen: PreviewScreen) {
        #expect(
            AppRoute.serverViews.filter { AppWindowPreview.isHighlighted($0, screen: screen) } == [screen.route])
    }

    @Test func eachScreenIsASidebarView() {
        #expect(PreviewScreen.backups.route == .backups)
        #expect(PreviewScreen.plugins.route == .plugins)
        #expect(PreviewScreen.files.route == .files)
    }

    @Test func theLooksStartAtTheAppDefaults() {
        let looks = PreviewLooks()
        #expect(looks.backupsLayout == .cards)
        #expect(looks.pluginsPaging == .infinite)
        #expect(looks.pluginsHeader == .rows)
        #expect(looks.filesViewMode == .list)
    }

    @Test func everySidebarLabelIsTranslated() {
        for route in AppRoute.serverViews {
            #expect(StringCatalog.entries[route.labelKey]?.japanese != nil, "\(route.labelKey)")
        }
    }

    @Test func everySidebarItemHasARealSymbol() {
        for route in AppRoute.serverViews {
            #expect(NSImage(systemSymbolName: route.symbol, accessibilityDescription: nil) != nil, "\(route.symbol)")
        }
    }
}
