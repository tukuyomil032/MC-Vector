// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("SidebarView")
@MainActor
struct SidebarViewTests {
    @Test func withoutGroupsEveryServerIsUnderServers() {
        let groups = SidebarView.serverGroups([Fixtures.server("a"), Fixtures.server("b")])
        #expect(groups.map(\.title) == [L10n.t("nav.servers")])
        #expect(groups[0].servers.map(\.id) == ["a", "b"])
    }

    @Test func namedGroupsComeFirstInFirstSeenOrderThenTheUngrouped() {
        let groups = SidebarView.serverGroups([
            Fixtures.server("1", groupName: "Survival"),
            Fixtures.server("2"),
            Fixtures.server("3", groupName: "Lobby"),
            Fixtures.server("4", groupName: "Survival"),
        ])
        #expect(groups.map(\.title) == ["Survival", "Lobby", L10n.t("server.list.ungrouped")])
        #expect(groups[0].servers.map(\.id) == ["1", "4"])
        #expect(groups[1].servers.map(\.id) == ["3"])
        #expect(groups[2].servers.map(\.id) == ["2"])
    }

    @Test func blankGroupNamesCountAsNoGroup() {
        let groups = SidebarView.serverGroups([
            Fixtures.server("1", groupName: "   "), Fixtures.server("2", groupName: ""),
        ])
        #expect(groups.map(\.title) == [L10n.t("nav.servers")])
        #expect(groups[0].servers.count == 2)
    }

    @Test func groupNamesAreTrimmedAndMerged() {
        let groups = SidebarView.serverGroups([
            Fixtures.server("1", groupName: " Lobby"), Fixtures.server("2", groupName: "Lobby "),
        ])
        #expect(groups.map(\.title) == ["Lobby"])
        #expect(groups[0].servers.map(\.id) == ["1", "2"])
    }

    @Test func onlyGroupedServersLeaveNoUngroupedSection() {
        let groups = SidebarView.serverGroups([Fixtures.server("1", groupName: "A")])
        #expect(groups.map(\.title) == ["A"])
    }

    @Test func noServersMakeNoSections() {
        #expect(SidebarView.serverGroups([]).isEmpty)
    }
}
