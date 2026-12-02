// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FilesToolbar+Menus")
@MainActor
struct FilesToolbarMenusTests {
    @Test func theRootFavoriteIsNamedAfterTheServer() {
        #expect(FilesToolbar.favoriteTitle("", serverName: "Lobby") == "Lobby")
        #expect(FilesToolbar.favoriteTitle("plugins/Essentials", serverName: "Lobby") == "plugins/Essentials")
    }

    @Test func theOverflowMenuDropsSpaces() {
        // The flexible space splits the sides, so it never reaches ».
        let overflow = ["trash", ToolbarLayout.spaceToken + "-1", "share"]
        #expect(FilesToolbar.overflowButtons(overflow) == ["trash", "share"])
        #expect(FilesToolbar.overflowButtons([]).isEmpty)
    }

    @Test(arguments: ["offline", "crashed"])
    func aStoppedServerCanStart(status: String) {
        #expect(FilesServerActions.canStart(status: status, downloadingJavaFor: nil, serverID: "a"))
        // Another server's Java download does not block this one.
        #expect(FilesServerActions.canStart(status: status, downloadingJavaFor: "b", serverID: "a"))
    }

    @Test func startWaitsForThisServersJava() {
        #expect(!FilesServerActions.canStart(status: "offline", downloadingJavaFor: "a", serverID: "a"))
    }

    @Test(arguments: ["online", "starting", "stopping", "restarting"])
    func aRunningServerCannotStartAgain(status: String) {
        #expect(!FilesServerActions.canStart(status: status, downloadingJavaFor: nil, serverID: "a"))
    }

    @Test func restartAndStopNeedARunningServer() {
        #expect(FilesServerActions.isOnline("online"))
        for status in ["offline", "crashed", "starting", "stopping"] {
            #expect(!FilesServerActions.isOnline(status), "\(status)")
        }
    }

    @Test func theServerSectionIsTranslated() {
        for key in [
            "native.files.overflowServer", "server.actions.start", "server.actions.restart", "server.actions.stop",
            "nav.settings", "native.files.groupBy", "native.files.new", "native.files.menu.view",
            "native.files.favorites",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
