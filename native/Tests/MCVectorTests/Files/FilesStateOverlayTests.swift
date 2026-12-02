// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FilesStateOverlay")
struct FilesStateOverlayTests {
    private func state(loading: Bool = false, items: Bool = true, visible: Bool = true, filtering: Bool = false)
        -> FilesStateOverlay.State?
    {
        FilesStateOverlay.state(isLoading: loading, hasItems: items, hasVisibleRows: visible, isFiltering: filtering)
    }

    @Test func aFirstLoadShowsTheSpinner() {
        #expect(state(loading: true, items: false, visible: false) == .loading)
    }

    @Test func aReloadKeepsTheOldRowsWithoutASpinner() {
        #expect(state(loading: true, items: true, visible: true) == nil)
        // Rows filtered away while reloading: wait for the result before saying "no matches".
        #expect(state(loading: true, items: true, visible: false, filtering: true) == nil)
    }

    @Test func anEmptyFolderSaysSo() {
        #expect(state(items: false, visible: false) == .emptyFolder)
    }

    @Test func aSearchWithoutMatchesSaysSo() {
        #expect(state(items: true, visible: false, filtering: true) == .noMatches)
    }

    @Test func rowsShowWithoutAnOverlay() {
        #expect(state() == nil)
        #expect(state(filtering: true) == nil)
    }

    @Test func theTextsAreTranslated() {
        for key in ["files.loading", "files.emptyFolder", "native.files.noMatches", "files.dropHint"] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
