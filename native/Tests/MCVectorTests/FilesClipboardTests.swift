// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("Files clipboard names")
struct FilesClipboardTests {
    @Test func keepsAnAvailableNameUnchanged() {
        #expect(FilesModel.pasteName(for: "server.properties", existing: [], suffix: "copy") == "server.properties")
    }

    @Test func addsCopyBeforeAnExtension() {
        #expect(
            FilesModel.pasteName(
                for: "server.properties", existing: ["server.properties"], suffix: "copy"
            ) == "server copy.properties"
        )
    }

    @Test func numbersRepeatedExtensionCollisions() {
        #expect(
            FilesModel.pasteName(
                for: "server.properties",
                existing: ["server.properties", "server copy.properties"],
                suffix: "copy"
            ) == "server copy 2.properties"
        )
    }

    @Test func addsCopyToNamesWithoutExtensions() {
        #expect(FilesModel.pasteName(for: "README", existing: ["README"], suffix: "copy") == "README copy")
    }

    @Test func treatsSingleDotfilesAsNamesWithoutExtensions() {
        #expect(FilesModel.pasteName(for: ".env", existing: [".env"], suffix: "copy") == ".env copy")
        #expect(FilesModel.pasteName(for: ".gitignore", existing: [".gitignore"], suffix: "copy") == ".gitignore copy")
    }

    @Test func keepsTheLeadingDotForMultiPartDotfiles() {
        #expect(
            FilesModel.pasteName(for: ".config.json", existing: [".config.json"], suffix: "copy")
                == ".config copy.json"
        )
    }

    @Test func skipsEveryOccupiedCopyCandidate() {
        #expect(
            FilesModel.pasteName(
                for: "notes.txt",
                existing: ["notes.txt", "notes copy.txt", "notes copy 2.txt"],
                suffix: "copy"
            ) == "notes copy 3.txt"
        )
    }

    @Test func usesTheLocalizedSuffixVerbatim() {
        #expect(
            FilesModel.pasteName(for: "world.zip", existing: ["world.zip"], suffix: "コピー")
                == "world コピー.zip"
        )
    }
}
