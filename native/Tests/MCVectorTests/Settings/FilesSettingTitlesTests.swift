// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Testing

@testable import MCVector

@Suite("Files setting titles")
struct FilesSettingTitlesTests {
    @Test func everyChoiceHasANameInBothLanguages() {
        for key in FilesViewMode.allCases.map(\.titleKey) + FileIconStyle.allCases.map(\.titleKey) {
            #expect(StringCatalog.entries[key]?.english != nil && StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
