// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("FilesOpenWith")
@MainActor
struct FilesOpenWithTests {
    private func app(_ name: String, isDefault: Bool = false) -> OpenWithApp {
        OpenWithApp(
            url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name,
            icon: NSImage(size: NSSize(width: 16, height: 16)), isDefault: isDefault)
    }

    @Test func identityIsTheApplicationURL() {
        let item = app("Editor")
        #expect(item.id == item.url)
    }

    @Test func defaultComesFirstThenNaturalNameOrder() {
        let items = [app("Editor 10"), app("Zulu", isDefault: true), app("Editor 2"), app("Alpha")]
        #expect(FilesModel.sortedOpenWithApps(items).map(\.name) == ["Zulu", "Alpha", "Editor 2", "Editor 10"])
    }

    @Test func absentAndRepeatedDefaultsAreHandled() {
        #expect(FilesModel.sortedOpenWithApps([]).isEmpty)
        #expect(FilesModel.sortedOpenWithApps([app("B"), app("A")]).map(\.name) == ["A", "B"])
        #expect(
            FilesModel.sortedOpenWithApps([app("B", isDefault: true), app("A", isDefault: true), app("C")]).map(\.name)
                == ["B", "C"])
    }

    @Test func unresolvedFileHasNoApplications() {
        #expect(FilesModel(serverID: "missing-open-with").openWithApps(for: "a.txt").isEmpty)
    }
}
