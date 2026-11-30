// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("BackupsView")
struct BackupsViewTests {
    @Test func noBackupsSaysSo() {
        #expect(BackupsView.listState(total: 0, shown: 0) == .noBackups)
    }

    @Test func aSearchWithoutMatchesSaysSo() {
        #expect(BackupsView.listState(total: 4, shown: 0) == .noMatches)
    }

    @Test func otherwiseTheListShows() {
        #expect(BackupsView.listState(total: 4, shown: 2) == .list)
        #expect(BackupsView.listState(total: 1, shown: 1) == .list)
    }

    @Test func theEmptyTextIsTranslated() {
        #expect(StringCatalog.entries["backups.empty"]?.japanese != nil)
    }
}
