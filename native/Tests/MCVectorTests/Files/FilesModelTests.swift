// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

/// FilesModel against the real core: each test lists a folder of its own
/// inside the fixture server (TestCore.workspace). One at a time: Show
/// Hidden Files is one app-wide setting the tests write.
@Suite("FilesModel", .serialized)
@MainActor
struct FilesModelTests {
    /// A workspace with folders `alpha` and `beta/inner`, files `b.txt` and
    /// `A.yml`, and a model opened on it.
    private func openWorkspace(_ name: String) async throws -> (model: FilesModel, url: URL, path: [String]) {
        let (url, relative) = try TestCore.workspace(name)
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("alpha"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("beta/inner"), withIntermediateDirectories: true)
        try TestDirectory.write("b\n", to: "b.txt", in: url)
        try TestDirectory.write("a: 1\n", to: "A.yml", in: url)
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [relative])
        await model.reload()
        return (model, url, [relative])
    }

    // MARK: Listing

    @Test func reloadListsTheFolderFoldersFirst() async throws {
        let (model, _, _) = try await openWorkspace("list")
        #expect(model.visibleRows.map(\.name) == ["alpha", "beta", "A.yml", "b.txt"])
        #expect(!model.isLoading)
    }

    @Test func hiddenFilesShowOnlyWhenAsked() async throws {
        let previous = UserDefaults.standard.object(forKey: FilesModel.hiddenKey)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: FilesModel.hiddenKey)
            } else {
                UserDefaults.standard.removeObject(forKey: FilesModel.hiddenKey)
            }
        }
        let (model, url, _) = try await openWorkspace("hidden")
        try TestDirectory.write("secret\n", to: ".hidden", in: url)
        model.showsHidden = false
        await model.reload()
        #expect(!model.visibleRows.contains { $0.name == ".hidden" })
        model.showsHidden = true
        #expect(model.visibleRows.contains { $0.name == ".hidden" })
    }

    @Test func showHiddenFollowsTheSettingEvenWhenAnotherThreadWritesIt() async throws {
        let model = FilesModel(serverID: "files-model-defaults-\(UUID().uuidString)")
        let before = UserDefaults.standard.bool(forKey: FilesModel.hiddenKey)
        defer { UserDefaults.standard.set(before, forKey: FilesModel.hiddenKey) }
        // A write off the main thread used to trap the main-actor observer.
        let key = FilesModel.hiddenKey
        await Task.detached { UserDefaults.standard.set(!before, forKey: key) }.value
        for _ in 0..<100 where model.showsHidden == before {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.showsHidden == !before)
    }

    @Test func theFilterMatchesNamesIgnoringCaseAndSpaces() async throws {
        let (model, _, _) = try await openWorkspace("filter")
        model.filter = "  a  "
        #expect(Set(model.visibleRows.map(\.name)) == ["alpha", "beta", "A.yml"])
        model.filter = "YML"
        #expect(model.visibleRows.map(\.name) == ["A.yml"])
        model.filter = "nothing"
        #expect(model.visibleRows.isEmpty)
    }

    @Test func aMissingFolderListsNothingAndSaysSo() async throws {
        let model = FilesModel(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        model.feedback = feedback
        model.navigate(to: ["no-such-folder-\(UUID().uuidString)"])
        await model.reload()
        #expect(model.items.isEmpty)
        #expect(feedback.toast?.kind == .error)
    }

    @Test func reloadKeepsOnlySelectedNamesThatStillExist() async throws {
        let (model, url, _) = try await openWorkspace("trim")
        model.selection = ["b.txt", "A.yml"]
        try FileManager.default.removeItem(at: url.appendingPathComponent("b.txt"))
        await model.reload()
        await Task.yield()
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.selection == ["A.yml"])
    }

    @Test func aPendingOpenOpensTheFileOnceListed() async throws {
        let (model, _, path) = try await openWorkspace("pending")
        model.pendingOpen = "A.yml"
        await model.reload()
        #expect(model.openedFile?.relative == (path + ["A.yml"]).joined(separator: "/"))
        #expect(model.pendingOpen == nil)
    }

    @Test func folderSizesArriveAfterTheList() async throws {
        let (model, _, path) = try await openWorkspace("sizes")
        for _ in 0..<100 where model.folderSizes[(path + ["alpha"]).joined(separator: "/")] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.folderSizes[(path + ["alpha"]).joined(separator: "/")] != nil)
    }

    // MARK: Navigation and history

    @Test func navigatingRecordsHistoryAndClearsTheFolderState() async throws {
        let (model, _, path) = try await openWorkspace("nav")
        model.selection = ["b.txt"]
        model.filter = "b"
        model.infoTarget = "b.txt"
        model.navigate(to: path + ["alpha"])
        #expect(model.path == path + ["alpha"])
        #expect(model.backStack.last == path)
        #expect(model.forwardStack.isEmpty)
        #expect(model.selection.isEmpty)
        #expect(model.filter.isEmpty)
        #expect(model.infoTarget == nil)
    }

    @Test func navigatingToTheSameFolderDoesNothing() async throws {
        let (model, _, path) = try await openWorkspace("same")
        let back = model.backStack
        model.selection = ["b.txt"]
        model.navigate(to: path)
        #expect(model.backStack == back)
        #expect(model.selection == ["b.txt"])
    }

    @Test func backAndForwardWalkTheHistory() async throws {
        let (model, _, path) = try await openWorkspace("history")
        model.navigate(to: path + ["beta"])
        model.navigate(to: path + ["beta", "inner"])
        model.goBack()
        #expect(model.path == path + ["beta"])
        #expect(model.forwardStack == [path + ["beta", "inner"]])
        model.goBack()
        #expect(model.path == path)
        model.goForward()
        #expect(model.path == path + ["beta"])
        model.navigate(to: path + ["alpha"])
        #expect(model.forwardStack.isEmpty)
    }

    @Test func backAndForwardWithNoHistoryStayPut() {
        let model = FilesModel(serverID: "files-model-empty-history")
        model.goBack()
        model.goForward()
        #expect(model.path.isEmpty)
    }

    @Test func upGoesToTheEnclosingFolderButNotAboveTheRoot() async throws {
        let (model, _, path) = try await openWorkspace("up")
        model.navigate(to: path + ["beta", "inner"])
        model.goUp()
        #expect(model.path == path + ["beta"])
        model.navigate(to: [])
        model.goUp()
        #expect(model.path.isEmpty)
    }

    @Test func relativeAndCurrentPathJoinWithSlashes() async throws {
        let (model, _, path) = try await openWorkspace("relative")
        #expect(model.currentPath == path.joined(separator: "/"))
        #expect(model.relative("b.txt") == (path + ["b.txt"]).joined(separator: "/"))
        model.navigate(to: [])
        #expect(model.relative("b.txt") == "b.txt")
    }

    // MARK: Opening

    @Test func openingAFolderNavigatesIntoIt() async throws {
        let (model, _, path) = try await openWorkspace("open-folder")
        model.open("alpha")
        #expect(model.path == path + ["alpha"])
        #expect(model.openedFile == nil)
    }

    @Test func openingAFileOpensItAtTheLineGiven() async throws {
        let (model, _, path) = try await openWorkspace("open-file")
        model.open("A.yml", atLine: 7)
        #expect(model.openedFile?.name == "A.yml")
        #expect(model.openedFile?.relative == (path + ["A.yml"]).joined(separator: "/"))
        #expect(model.openedFile?.line == 7)
        #expect(model.openedFile?.size == 5)
    }

    @Test func openingAnUnknownNameDoesNothing() async throws {
        let (model, _, path) = try await openWorkspace("open-none")
        model.open("missing")
        #expect(model.path == path)
        #expect(model.openedFile == nil)
    }

    // MARK: Selection

    @Test func selectAllTogglesEveryVisibleRow() async throws {
        let (model, _, _) = try await openWorkspace("select-all")
        #expect(!model.allSelected)
        model.toggleSelectAll()
        #expect(model.allSelected)
        #expect(model.selection == Set(model.visibleRows.map(\.name)))
        model.toggleSelectAll()
        #expect(model.selection.isEmpty)
    }

    @Test func selectAllWithAFilterSelectsOnlyWhatShows() async throws {
        let (model, _, _) = try await openWorkspace("select-filter")
        model.filter = "txt"
        model.toggleSelectAll()
        #expect(model.selection == ["b.txt"])
    }

    @Test func anEmptyFolderIsNeverAllSelected() {
        let model = FilesModel(serverID: "files-model-empty")
        #expect(!model.allSelected)
    }

    @Test func toggleAddsAndRemovesOneName() async throws {
        let (model, _, _) = try await openWorkspace("toggle")
        model.toggle("b.txt")
        #expect(model.selection == ["b.txt"])
        model.toggle("A.yml")
        model.toggle("b.txt")
        #expect(model.selection == ["A.yml"])
        #expect(model.selectedRows.map(\.name) == ["A.yml"])
    }

    // MARK: Favorites

    @Test func favoritesToggleAndPersistPerServer() async throws {
        let serverID = "files-model-favorites-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "files.favorites:\(serverID)") }
        let model = FilesModel(serverID: serverID)
        #expect(!model.isFavorite)
        model.toggleFavorite()
        #expect(model.isFavorite)
        #expect(model.favorites == [""])
        model.toggleFavorite("plugins/Essentials")
        #expect(FilesModel(serverID: serverID).favorites == ["", "plugins/Essentials"])
        model.toggleFavorite("plugins/Essentials")
        #expect(model.favorites == [""])
        #expect(FilesModel(serverID: "other-\(serverID)").favorites.isEmpty)
    }

    @Test func openingAFavoriteNavigatesThere() {
        let model = FilesModel(serverID: "files-model-open-favorite")
        model.openFavorite("plugins/Essentials")
        #expect(model.path == ["plugins", "Essentials"])
        model.openFavorite("")
        #expect(model.path.isEmpty)
    }

    // MARK: Columns

    @Test func columnRowsHideHiddenAndPutFoldersFirstByName() async throws {
        let previous = UserDefaults.standard.object(forKey: FilesModel.hiddenKey)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: FilesModel.hiddenKey)
            } else {
                UserDefaults.standard.removeObject(forKey: FilesModel.hiddenKey)
            }
        }
        let (model, url, _) = try await openWorkspace("columns")
        try TestDirectory.write("secret\n", to: ".hidden", in: url)
        model.showsHidden = false
        await model.reload()
        let names = model.columnRows(model.items).map(\.name)
        #expect(names == ["alpha", "beta", "A.yml", "b.txt"])
        model.showsHidden = true
        #expect(model.columnRows(model.items).map(\.name) == ["alpha", "beta", ".hidden", "A.yml", "b.txt"])
    }

    @Test func sortOrderChangesNamesWithinFoldersAndFiles() async throws {
        let (model, _, _) = try await openWorkspace("sort-order")
        model.sortOrder = [KeyPathComparator(\.sortName, order: .reverse)]
        #expect(model.visibleRows.map(\.name) == ["beta", "alpha", "b.txt", "A.yml"])
    }

    @Test func sectionsReflectTheSelectedGrouping() async throws {
        let (model, _, _) = try await openWorkspace("sections")
        let previous = UserDefaults.standard.object(forKey: FilesGrouping.storageKey)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: FilesGrouping.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: FilesGrouping.storageKey)
            }
        }

        model.grouping = .none
        #expect(model.sections.count == 1)
        #expect(model.sections[0].rows.map(\.name) == model.visibleRows.map(\.name))

        model.grouping = .kind
        #expect(model.sections.map(\.id) == ["folder", "config", "text"])
        #expect(model.sections.flatMap(\.rows).count == model.visibleRows.count)
    }

    @Test func groupingLoadsAndPersistsItsAppWidePreference() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FilesGrouping.storageKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: FilesGrouping.storageKey)
            } else {
                defaults.removeObject(forKey: FilesGrouping.storageKey)
            }
        }

        defaults.removeObject(forKey: FilesGrouping.storageKey)
        let initial = FilesModel(serverID: "files-model-grouping-\(UUID().uuidString)")
        #expect(initial.grouping == .none)
        initial.grouping = .modified
        #expect(defaults.string(forKey: FilesGrouping.storageKey) == FilesGrouping.modified.rawValue)
        #expect(FilesModel(serverID: "files-model-grouping-reload-\(UUID().uuidString)").grouping == .modified)

        defaults.set("invalid", forKey: FilesGrouping.storageKey)
        #expect(FilesModel(serverID: "files-model-grouping-invalid-\(UUID().uuidString)").grouping == .none)
    }

    @Test func iconSizeDefaultsTo64AndPersistsAcrossModels() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FilesModel.iconSizeKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: FilesModel.iconSizeKey)
            } else {
                defaults.removeObject(forKey: FilesModel.iconSizeKey)
            }
        }

        defaults.removeObject(forKey: FilesModel.iconSizeKey)
        let model = FilesModel(serverID: "files-model-icon-size-\(UUID().uuidString)")
        #expect(model.iconSize == 64)
        model.iconSize = 96
        #expect(defaults.double(forKey: FilesModel.iconSizeKey) == 96)
        #expect(FilesModel(serverID: "files-model-icon-size-reload-\(UUID().uuidString)").iconSize == 96)

        model.iconSize = 0
        #expect(FilesModel(serverID: "files-model-icon-size-zero-\(UUID().uuidString)").iconSize == 64)
    }

    @Test func viewModeIsRememberedPerFolderAndColumnsStayWhileBrowsing() {
        let preferred = FilesViewMode.preferred
        let serverID = "files-model-view-mode-\(UUID().uuidString)"
        defer {
            for folder in ["", "one", "two"] {
                FilesViewMode.forget(serverID: serverID, folder: folder)
            }
        }

        let model = FilesModel(serverID: serverID)
        #expect(model.viewMode == preferred)
        model.viewMode = .gallery
        model.navigate(to: ["one"])
        #expect(model.viewMode == preferred)
        model.viewMode = .list
        model.navigate(to: [])
        #expect(model.viewMode == .gallery)
        model.navigate(to: ["one"])
        #expect(model.viewMode == .list)

        model.viewMode = .columns
        model.navigate(to: ["two"])
        #expect(model.viewMode == .columns)
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "two") == nil)
    }

    @Test func leavingAFolderKeepsItsRowsAsAColumn() async throws {
        let (model, _, path) = try await openWorkspace("column-keep")
        model.navigate(to: path + ["alpha"])
        #expect(model.columnListings[path.joined(separator: "/")]?.map(\.name) == ["alpha", "beta", "A.yml", "b.txt"])
    }

    @Test func loadColumnListsAFolderOnce() async throws {
        let (model, _, path) = try await openWorkspace("column-load")
        let key = (path + ["beta"]).joined(separator: "/")
        await model.loadColumn(path + ["beta"])
        #expect(model.columnListings[key]?.map(\.name) == ["inner"])
        // The current folder is never loaded as a column.
        await model.loadColumn(path)
        #expect(model.columnListings[path.joined(separator: "/")] == nil)
    }

    // MARK: Busy

    @Test func busyFollowsTheRunningActivity() {
        let model = FilesModel(serverID: "files-model-busy")
        #expect(!model.isBusy)
        model.activity = FileActivity(anchor: .folder, message: "m", state: .running)
        #expect(model.isBusy)
        model.activity?.state = .done
        #expect(!model.isBusy)
    }
}
