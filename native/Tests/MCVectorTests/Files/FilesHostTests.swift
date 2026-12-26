// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import Testing

@testable import MCVector

@Suite("FilesHost")
@MainActor
struct FilesHostTests {
    @Test func theModelUsesTheServersFolderAndSettings() {
        let host = FilesHost(serverID: "a", serverName: { "Survival" })
        #expect(host.model.serverID == "a")
        #expect(host.model.configuration.rootTitle() == "Survival")
        #expect(host.model.canWrite)
        #expect(host.model.canArchive)
    }

    @Test func openingAFileShowsItInTheHost() async throws {
        let workspace = try TestCore.workspace("host-open")
        try TestDirectory.write("motd: hi\n", to: "server.yml", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        host.model.navigate(to: [workspace.relative])
        await host.model.reload()
        host.openPendingFile()
        #expect(host.openedFile == nil)
        host.model.open("server.yml", atLine: 4)
        #expect(
            host.openedFile
                == OpenedFile(relative: "\(workspace.relative)/server.yml", name: "server.yml", size: 9, line: 4))
    }

    @Test func aPendingFileOpensOnceItsFolderIsListed() async throws {
        let workspace = try TestCore.workspace("host-pending")
        try TestDirectory.write("{}", to: "pending.json", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        host.pendingOpen = "pending.json"
        await host.model.reload()
        host.openPendingFile()
        #expect(host.pendingOpen == "pending.json")
        #expect(host.openedFile == nil)
        host.model.navigate(to: [workspace.relative])
        await host.model.reload()
        host.openPendingFile()
        #expect(host.openedFile?.relative == "\(workspace.relative)/pending.json")
        #expect(host.pendingOpen == nil)
    }

    @Test func feedbackReachesTheModel() {
        let host = FilesHost(serverID: "a")
        let feedback = FeedbackCenter()
        host.feedback = feedback
        #expect(host.model.feedback as? FeedbackCenter === feedback)
    }
}
