// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// ImportServerSheet's rules: the cancel meaning, the folder button and hint
/// before and after a folder is picked, the EULA warning and the software note.
/// Pure values, no core.
@Suite("ImportServerSheet")
struct ImportServerSheetTests {
    @Test func cancelStopsAnImportOrClosesTheSheet() {
        #expect(ImportServerRules.cancelKey(isCreating: true) == "native.addServer.cancel")
        #expect(ImportServerRules.cancelKey(isCreating: false) == "common.cancel")
    }

    @Test func theFolderButtonAsksForAFolderUntilOneIsPicked() {
        #expect(ImportServerRules.folderButtonKey(hasFolder: false) == "importServer.selectButton")
        #expect(ImportServerRules.folderButtonKey(hasFolder: true) == "native.import.chooseAnother")
    }

    @Test func theFolderHintChangesOnceAFolderIsPicked() {
        #expect(ImportServerRules.folderHintKey(hasFolder: false) == "importServer.folderHint")
        #expect(ImportServerRules.folderHintKey(hasFolder: true) == "native.import.copyHint")
    }

    @Test func anEulaThatIsNotAcceptedInTheFolderIsWarnedAbout() {
        #expect(ImportServerRules.showsEulaWarning(eulaAccepted: false))
        #expect(!ImportServerRules.showsEulaWarning(eulaAccepted: true))
    }

    @Test func aSoftwareTheFolderDoesNotRevealIsSaidSo() {
        #expect(ImportServerRules.softwareNoteKey(detected: false) == "native.import.softwareUnknown")
        #expect(ImportServerRules.softwareNoteKey(detected: true) == nil)
    }

    @Test func everyKeyTheSheetUsesHasJapaneseText() {
        let keys = [
            "importServer.title", "importServer.folderLabel", "importServer.folderPlaceholder",
            "importServer.selectButton", "importServer.folderHint", "native.import.chooseAnother",
            "native.import.copyHint", "importServer.analyzing", "importServer.eulaTitle", "importServer.eulaWarning",
            "importServer.nameLabel", "importServer.versionLabel", "native.import.softwareUnknown",
            "native.import.copying", "native.addServer.cancel", "common.cancel", "importServer.importButton",
            "importServer.toast.success", "importServer.toast.failed", "importServer.noJarTitle",
            "importServer.noJarBody", "common.close",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
