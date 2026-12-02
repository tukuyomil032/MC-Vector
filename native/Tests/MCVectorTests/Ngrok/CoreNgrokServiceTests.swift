// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("CoreNgrokService")
struct CoreNgrokServiceTests {
    @Test func tokenStatesMapOneToOne() {
        #expect(CoreNgrokService.tokenState(.missing) == .missing)
        #expect(CoreNgrokService.tokenState(.present) == .present)
        #expect(CoreNgrokService.tokenState(.accessDenied) == .accessDenied)
    }

    @Test func downloadProgressBecomesAFraction() {
        #expect(CoreNgrokService.state(.downloading(progress: 0), url: nil) == .downloading(0))
        #expect(CoreNgrokService.state(.downloading(progress: 50), url: nil) == .downloading(0.5))
        #expect(CoreNgrokService.state(.downloading(progress: 250), url: nil) == .downloading(1))
    }

    @Test func connectedCarriesItsURL() {
        #expect(CoreNgrokService.state(.connected, url: "tcp://h:1") == .connected(url: "tcp://h:1"))
    }

    @Test func connectedWithoutAURLIsStillConnecting() {
        #expect(CoreNgrokService.state(.connected, url: nil) == .connecting)
    }

    @Test func theOtherStatesKeepTheirMeaning() {
        #expect(CoreNgrokService.state(.stopped, url: nil) == .stopped)
        #expect(CoreNgrokService.state(.connecting, url: nil) == .connecting)
        #expect(CoreNgrokService.state(.stopping, url: nil) == .stopping)
        #expect(CoreNgrokService.state(.error(message: "boom"), url: nil) == .error("boom"))
    }

    @Test func aSnapshotKeepsTheServerAndLog() {
        let value = CoreNgrokService.snapshot(
            NgrokSnapshot(status: .connected, url: "tcp://h:1", serverId: "a", recentLog: ["x", "y"]))
        #expect(value == NgrokSnapshotValue(state: .connected(url: "tcp://h:1"), serverID: "a", log: ["x", "y"]))
    }
}
