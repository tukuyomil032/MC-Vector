// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("ServerStatusStyle")
struct ThemeTests {
    static let statuses = ["online", "offline", "starting", "stopping", "restarting", "crashed"]

    @Test(arguments: statuses)
    func knownStatusesHaveTheirOwnKey(status: String) {
        #expect(ServerStatusStyle.labelKey(status) == "server.status.\(status)")
        #expect(StringCatalog.entries[ServerStatusStyle.labelKey(status)] != nil)
    }

    @Test(arguments: ["", "unknown", "ONLINE"])
    func unknownStatusesReadAsOffline(status: String) {
        #expect(ServerStatusStyle.labelKey(status) == "server.status.offline")
        #expect(ServerStatusStyle.color(status) == .secondary)
        #expect(!ServerStatusStyle.canStart(status))
    }

    @Test func colorsFollowTheState() {
        #expect(ServerStatusStyle.color("online") == .green)
        #expect(ServerStatusStyle.color("starting") == .orange)
        #expect(ServerStatusStyle.color("stopping") == .orange)
        #expect(ServerStatusStyle.color("restarting") == .orange)
        #expect(ServerStatusStyle.color("crashed") == .red)
        #expect(ServerStatusStyle.color("offline") == .secondary)
    }

    @Test(arguments: statuses)
    func onlyStoppedOrCrashedServersCanStart(status: String) {
        #expect(ServerStatusStyle.canStart(status) == (status == "offline" || status == "crashed"))
    }
}
