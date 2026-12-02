// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("AppWindowPreview")
struct AppWindowPreviewTests {
    @Test func onlyTheBackupsRowIsPicked() {
        #expect(AppRoute.serverViews.filter { AppWindowPreview.isHighlighted($0) } == [.backups])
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
