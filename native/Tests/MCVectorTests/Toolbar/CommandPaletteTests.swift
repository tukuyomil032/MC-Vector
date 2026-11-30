// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("CommandPalette")
@MainActor
struct CommandPaletteTests {
    private func item(_ id: String, title: String? = nil, group: String = "G", keywords: String = "")
        -> CommandPaletteItem
    {
        CommandPaletteItem(
            id: id, title: title ?? id, symbol: "circle", group: group, keywords: keywords, run: {})
    }

    private func catalog(status: String?, selected: String? = "a") -> [CommandPaletteItem] {
        let app = AppState()
        app.setServersForPreview(
            [Fixtures.server("a", name: "Alpha", groupName: "Lobby"), Fixtures.server("b", name: "Beta")],
            selected: selected)
        let runtime = ServerRuntime(feedback: FeedbackCenter())
        if let status { runtime.setForCapture(serverID: "a", status: status, lines: [], memory: nil) }
        return CommandPaletteCatalog.items(app: app, runtime: runtime)
    }

    // MARK: Search

    @Test func anEmptyQueryListsEverything() {
        let items = [item("a"), item("b")]
        #expect(CommandPaletteSearch.matches(items, query: "").map(\.id) == ["a", "b"])
        #expect(CommandPaletteSearch.matches(items, query: "   ").map(\.id) == ["a", "b"])
    }

    @Test func titleKeywordsAndGroupAllMatchIgnoringCase() {
        let items = [
            item("t", title: "Start Server"), item("k", title: "x", keywords: "restart"),
            item("g", title: "y", group: "Servers"), item("n", title: "none", group: "Other"),
        ]
        #expect(CommandPaletteSearch.matches(items, query: "START").map(\.id) == ["t", "k"])
        #expect(CommandPaletteSearch.matches(items, query: " servers ").map(\.id) == ["g"])
        #expect(CommandPaletteSearch.matches(items, query: "server").map(\.id) == ["t", "g"])
        #expect(CommandPaletteSearch.matches(items, query: "zzz").isEmpty)
    }

    @Test func groupsKeepTheOrderTheirFirstItemHas() {
        let items = [item("1", group: "B"), item("2", group: "A"), item("3", group: "B"), item("4", group: "C")]
        #expect(CommandPaletteSearch.groups(of: items) == ["B", "A", "C"])
        #expect(CommandPaletteSearch.groups(of: []).isEmpty)
    }

    @Test func steppingMovesAndWrapsAtBothEnds() {
        let items = [item("a"), item("b"), item("c")]
        #expect(CommandPaletteSearch.step(from: "a", in: items, by: 1) == "b")
        #expect(CommandPaletteSearch.step(from: "c", in: items, by: 1) == "a")
        #expect(CommandPaletteSearch.step(from: "a", in: items, by: -1) == "c")
        #expect(CommandPaletteSearch.step(from: "b", in: items, by: 4) == "c")
        #expect(CommandPaletteSearch.step(from: "b", in: items, by: -5) == "c")
    }

    @Test func steppingFromSomethingNotListedStartsAtTheFirst() {
        let items = [item("a"), item("b")]
        #expect(CommandPaletteSearch.step(from: nil, in: items, by: 1) == "b")
        #expect(CommandPaletteSearch.step(from: "gone", in: items, by: 0) == "a")
    }

    @Test func steppingThroughNothingGivesNothing() {
        #expect(CommandPaletteSearch.step(from: "a", in: [], by: 1) == nil)
    }

    // MARK: Catalog

    @Test func navigationListsTheServerViewsProxyAndSettings() {
        let ids = catalog(status: nil).map(\.id)
        for route in AppRoute.serverViews + [.proxy] {
            #expect(ids.contains("nav-\(route.rawValue)"))
        }
        #expect(ids.contains("settings"))
        #expect(catalog(status: nil).first { $0.id == "settings" }?.shortcut == "⌘,")
    }

    @Test(arguments: ["offline", "crashed"])
    func aStoppedServerOffersOnlyStart(status: String) {
        let ids = Set(catalog(status: status).map(\.id))
        #expect(ids.contains("server-start"))
        #expect(!ids.contains("server-stop"))
        #expect(!ids.contains("server-restart"))
    }

    @Test func anOnlineServerOffersStopAndRestart() {
        let ids = Set(catalog(status: "online").map(\.id))
        #expect(!ids.contains("server-start"))
        #expect(ids.contains("server-stop"))
        #expect(ids.contains("server-restart"))
    }

    @Test(arguments: ["starting", "stopping", "restarting"])
    func aChangingServerOffersNoActions(status: String) {
        let ids = Set(catalog(status: status).map(\.id))
        #expect(ids.isDisjoint(with: ["server-start", "server-stop", "server-restart"]))
    }

    @Test func withoutASelectedServerThereAreNoServerActions() {
        let ids = Set(catalog(status: nil, selected: nil).map(\.id))
        #expect(ids.isDisjoint(with: ["server-start", "server-stop", "server-restart"]))
    }

    @Test func everyServerIsListedWithItsSoftwareAndGroup() throws {
        let items = catalog(status: nil)
        let alpha = try #require(items.first { $0.id == "server-a" })
        #expect(alpha.title == "Alpha")
        #expect(alpha.detail == "Paper 1.21.10")
        #expect(alpha.keywords == "Lobby")
        #expect(items.contains { $0.id == "server-b" })
        #expect(items.contains { $0.id == "add-server" })
    }

    @Test func idsAreUnique() {
        let ids = catalog(status: "online").map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func runningItemsActOnTheApp() throws {
        let app = AppState()
        app.setServersForPreview([Fixtures.server("a"), Fixtures.server("b")], selected: "a")
        let items = CommandPaletteCatalog.items(app: app, runtime: ServerRuntime(feedback: FeedbackCenter()))
        try #require(items.first { $0.id == "nav-files" }).run()
        #expect(app.route == .files)
        try #require(items.first { $0.id == "server-b" }).run()
        #expect(app.selectedServerID == "b")
        try #require(items.first { $0.id == "add-server" }).run()
        #expect(app.activeSheet == .addServerChoice)
        try #require(items.first { $0.id == "settings" }).run()
        #expect(app.settingsRequest?.page == .app(.general))
    }
}
