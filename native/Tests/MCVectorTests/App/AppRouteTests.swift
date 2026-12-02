// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("AppRoute")
struct AppRouteTests {
    @Test func rawValuesAreReactViewIDs() {
        #expect(AppRoute.generalSettings.rawValue == "general-settings")
        #expect(AppRoute.proxyHelp.rawValue == "proxy-help")
        #expect(AppRoute.ngrokGuide.rawValue == "ngrok-guide")
        #expect(AppRoute(rawValue: "dashboard") == .dashboard)
        #expect(AppRoute(rawValue: "ui-lab") == nil)
    }

    @Test func serverViewsAreInSidebarOrder() {
        #expect(AppRoute.serverViews == [.dashboard, .console, .users, .files, .plugins, .backups])
    }

    @Test(arguments: AppRoute.allCases)
    func serverViewsNeedASelectedServer(route: AppRoute) {
        let expected: Set<AppRoute> = [
            .dashboard, .console, .users, .files, .plugins, .backups, .properties, .generalSettings,
        ]
        #expect(route.isServerView == expected.contains(route))
    }

    @Test(arguments: AppRoute.allCases)
    func everyRouteHasATranslatedLabel(route: AppRoute) {
        let entry = StringCatalog.entries[route.labelKey]
        #expect(entry?.english?.isEmpty == false, "\(route.labelKey) has no English text")
        #expect(entry?.japanese?.isEmpty == false, "\(route.labelKey) has no Japanese text")
    }

    @Test(arguments: AppRoute.allCases)
    func everyRouteHasARealSymbol(route: AppRoute) {
        #expect(NSImage(systemSymbolName: route.symbol, accessibilityDescription: nil) != nil, "\(route.symbol)")
    }

    @Test func proxyAndItsHelpShareTheirLabelAndSymbol() {
        #expect(AppRoute.proxy.labelKey == AppRoute.proxyHelp.labelKey)
        #expect(AppRoute.proxy.symbol == AppRoute.proxyHelp.symbol)
    }

    @Test func theGuidesNameThemselvesInTheHeader() {
        #expect(AppRoute.proxyHelp.titleKey == "proxyHelp.title")
        #expect(AppRoute.ngrokGuide.titleKey == "ngrokGuide.title")
        #expect(AppRoute.proxy.titleKey == AppRoute.proxy.labelKey)
        #expect(AppRoute.files.titleKey == AppRoute.files.labelKey)
    }

    @Test(arguments: AppRoute.allCases)
    func everyHeaderTitleIsTranslated(route: AppRoute) {
        #expect(StringCatalog.entries[route.titleKey]?.japanese?.isEmpty == false, "\(route.titleKey)")
    }
}
