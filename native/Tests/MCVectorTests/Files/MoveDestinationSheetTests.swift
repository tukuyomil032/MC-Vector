// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("MoveDestinationSheet")
@MainActor
struct MoveDestinationSheetTests {
    @Test func anEntryCannotGoIntoItselfOrInsideIt() {
        let entries = ["plugins/Essentials"]
        #expect(MoveDestinationSheet.isInside("plugins/Essentials", entries: entries))
        #expect(MoveDestinationSheet.isInside("plugins/Essentials/lang", entries: entries))
    }

    @Test func aSiblingWithTheSamePrefixIsFine() {
        #expect(!MoveDestinationSheet.isInside("plugins/EssentialsX", entries: ["plugins/Essentials"]))
        #expect(!MoveDestinationSheet.isInside("plugins", entries: ["plugins/Essentials"]))
    }

    @Test func theFolderTheEntriesAreInIsTheCurrentLocation() {
        #expect(MoveDestinationSheet.isCurrentLocation("plugins", entries: ["plugins/a.jar", "plugins/b.jar"]))
        #expect(MoveDestinationSheet.isCurrentLocation("", entries: ["server.properties"]))
    }

    @Test func entriesFromDifferentFoldersHaveNoCurrentLocation() {
        #expect(!MoveDestinationSheet.isCurrentLocation("plugins", entries: ["plugins/a.jar", "config/b.yml"]))
        #expect(!MoveDestinationSheet.isCurrentLocation("config", entries: ["plugins/a.jar"]))
    }

    @Test func oneEntryIsNamedAndSeveralAreCounted() {
        #expect(
            MoveDestinationSheet.subject(["config/paper.yml"])
                == L10n.t("native.files.quoted", ["name": "paper.yml"]))
        #expect(MoveDestinationSheet.subject(["a", "b", "c"]) == L10n.t("native.files.itemCount", ["count": 3]))
    }

    @Test func emptyEntriesHaveNoDescendantAndUseTheEmptyPluralSubject() {
        #expect(!MoveDestinationSheet.isInside("plugins", entries: []))
        #expect(MoveDestinationSheet.isCurrentLocation("plugins", entries: []))
        #expect(MoveDestinationSheet.subject([]) == L10n.t("native.files.itemCount", ["count": 0]))
    }
}
