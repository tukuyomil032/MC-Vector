// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("ServerToolbar")
@MainActor
struct ServerToolbarTests {
    private func app(selected: String? = "a", route: AppRoute = .dashboard) -> AppState {
        let app = AppState()
        app.setServersForPreview([Fixtures.server("a")], selected: selected)
        app.navigate(to: route)
        return app
    }

    @Test(arguments: AppRoute.serverViews)
    func serverViewsShowTheServerActions(route: AppRoute) {
        #expect(ServerToolbar.showsServerActions(app(route: route)))
    }

    @Test func appWideViewsDoNot() {
        #expect(!ServerToolbar.showsServerActions(app(route: .proxy)))
    }

    @Test func withoutAServerThereAreNone() {
        #expect(!ServerToolbar.showsServerActions(app(selected: nil, route: .console)))
    }

    @Test func theFileBrowserHasItsOwnBar() {
        let app = app(route: .files)
        #expect(ServerToolbar.filesModel(app) === app.files(for: "a"))
    }

    @Test func theEditorUsesTheWindowsBar() {
        let app = app(route: .files)
        app.files(for: "a").openedFile = OpenedFile(relative: "a.yml", name: "a.yml", size: 1)
        #expect(ServerToolbar.filesModel(app) == nil)
    }

    @Test func otherViewsUseTheWindowsBar() {
        #expect(ServerToolbar.filesModel(app(route: .console)) == nil)
        #expect(ServerToolbar.filesModel(app(selected: nil, route: .files)) == nil)
    }
}
