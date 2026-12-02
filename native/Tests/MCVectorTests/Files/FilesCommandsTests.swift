// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// When the File, Edit, View and Go menu items for the Files view are enabled.
@Suite("FilesCommands")
@MainActor
struct FilesCommandsTests {
    private func model() -> FilesModel { FilesModel(serverID: TestCore.serverID) }

    @Test(arguments: [
        FilesCommands.Item.newFolderWithSelection, .pasteMove, .back, .forward, .up,
    ])
    func nothingIsEnabledWithoutAFilesView(item: FilesCommands.Item) {
        #expect(!FilesCommands.isEnabled(item, nil))
    }

    @Test func newFolderWithSelectionNeedsASelectionAndNoRunningAction() {
        let model = model()
        #expect(!FilesCommands.isEnabled(.newFolderWithSelection, model))
        model.selection = ["a.yml"]
        #expect(FilesCommands.isEnabled(.newFolderWithSelection, model))
        model.activity = FileActivity(anchor: .folder, message: "", state: .running)
        #expect(!FilesCommands.isEnabled(.newFolderWithSelection, model))
    }

    @Test func pasteMoveWaitsForARunningAction() {
        let model = model()
        #expect(FilesCommands.isEnabled(.pasteMove, model))
        model.activity = FileActivity(anchor: .folder, message: "", state: .running)
        #expect(!FilesCommands.isEnabled(.pasteMove, model))
        model.activity?.state = .done
        #expect(FilesCommands.isEnabled(.pasteMove, model))
    }

    @Test func goFollowsTheHistoryAndThePath() {
        let model = model()
        #expect(!FilesCommands.isEnabled(.back, model))
        #expect(!FilesCommands.isEnabled(.up, model))
        model.navigate(to: ["plugins"])
        #expect(FilesCommands.isEnabled(.back, model))
        #expect(FilesCommands.isEnabled(.up, model))
        #expect(!FilesCommands.isEnabled(.forward, model))
        model.goBack()
        #expect(FilesCommands.isEnabled(.forward, model))
        #expect(!FilesCommands.isEnabled(.up, model))
    }

    @Test func favoritesAreTitledByTheirLastFolder() {
        #expect(FilesCommands.favoriteTitle("plugins/Essentials") == "Essentials")
        #expect(FilesCommands.favoriteTitle("logs") == "logs")
        #expect(FilesCommands.favoriteTitle("") == L10n.t("native.files.menu.serverFolder"))
    }

    @Test func theMenuTextsAreTranslated() {
        var keys = [
            "native.files.toolbarNewFolderWithSelection", "native.files.pasteMove", "native.files.menu.groupBy",
            "native.files.showHidden", "native.files.menu.customizeToolbar", "native.files.menu.go",
            "native.files.back", "native.files.forward", "native.files.menu.up", "native.files.favorites",
            "native.files.menu.serverFolder",
        ]
        keys += FilesViewMode.allCases.map { "native.files.menu.view.\($0.rawValue)" }
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
