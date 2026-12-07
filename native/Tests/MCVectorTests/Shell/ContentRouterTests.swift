// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("ContentRouter")
@MainActor
struct ContentRouterTests {
    private let failure = CoreError(code: "registry.read_failed", message: "m", retryable: true)

    @Test(arguments: [AppRoute.proxy, .proxyHelp, .ngrokGuide])
    func appWideRoutesShowWhateverTheServersAre(route: AppRoute) {
        #expect(
            ContentRouter.screen(route: route, load: .loading, selected: nil, hasServers: false) == .appWide(route))
        #expect(
            ContentRouter.screen(route: route, load: .failed(failure), selected: "a", hasServers: true)
                == .appWide(route))
    }

    @Test func aFailedLoadShowsTheError() {
        #expect(
            ContentRouter.screen(route: .files, load: .failed(failure), selected: "a", hasServers: true)
                == .failed(failure))
    }

    @Test func loadingShowsProgress() {
        #expect(ContentRouter.screen(route: .console, load: .loading, selected: "a", hasServers: true) == .loading)
    }

    @Test(arguments: AppRoute.serverViews)
    func aSelectedServerShowsItsView(route: AppRoute) {
        #expect(ContentRouter.screen(route: route, load: .loaded, selected: "a", hasServers: true) == .server("a"))
    }

    @Test func noSelectionTellsWhetherAnyServerExists() {
        #expect(
            ContentRouter.screen(route: .dashboard, load: .loaded, selected: nil, hasServers: false)
                == .noServer(hasServers: false))
        #expect(
            ContentRouter.screen(route: .dashboard, load: .loaded, selected: nil, hasServers: true)
                == .noServer(hasServers: true))
    }

    @Test func theContentKeyChangesWithEveryPart() {
        let keys = [
            ContentRouter.contentKey(load: .loading, selected: nil, route: .dashboard),
            ContentRouter.contentKey(load: .loaded, selected: nil, route: .dashboard),
            ContentRouter.contentKey(load: .failed(failure), selected: nil, route: .dashboard),
            ContentRouter.contentKey(load: .loaded, selected: "a", route: .dashboard),
            ContentRouter.contentKey(load: .loaded, selected: "a", route: .files),
        ]
        #expect(Set(keys).count == keys.count)
        #expect(keys[3] == "loaded-a-dashboard")
        #expect(keys[1] == "loaded-none-dashboard")
    }

    /// Files and Backups are built on a Table, so they only fade; the
    /// others rise in.
    @Test(arguments: AppRoute.allCases)
    func filesAndBackupsHostATable(route: AppRoute) {
        #expect(route.hostsTable == (route == .files || route == .backups))
    }
}
