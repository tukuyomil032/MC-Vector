// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("FilesViewMode", .serialized)
@MainActor
struct FilesViewModeTests {
    @Test(arguments: [
        (FilesViewMode.icons, "square.grid.2x2", "1"),
        (FilesViewMode.list, "list.bullet", "2"),
        (FilesViewMode.columns, "rectangle.split.3x1", "3"),
        (FilesViewMode.gallery, "rectangle.on.rectangle", "4"),
    ])
    func modesExposeTheirLabelKeySymbolAndShortcut(mode: FilesViewMode, symbol: String, shortcut: Character) {
        #expect(mode.id == mode)
        #expect(mode.titleKey == "native.files.view.\(mode.rawValue)")
        #expect(mode.symbol == symbol)
        #expect(mode.shortcut == shortcut)
    }

    @Test func preferredModeDefaultsToListWhenUnsetOrInvalid() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FilesViewMode.defaultKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: FilesViewMode.defaultKey)
            } else {
                defaults.removeObject(forKey: FilesViewMode.defaultKey)
            }
        }

        defaults.removeObject(forKey: FilesViewMode.defaultKey)
        #expect(FilesViewMode.preferred == .list)
        defaults.set("unknown", forKey: FilesViewMode.defaultKey)
        #expect(FilesViewMode.preferred == .list)
        defaults.set(FilesViewMode.gallery.rawValue, forKey: FilesViewMode.defaultKey)
        #expect(FilesViewMode.preferred == .gallery)
    }

    @Test func rememberedModesAreIndependentByServerAndFolder() {
        let serverID = "files-view-mode-\(UUID().uuidString)"
        defer {
            for (server, folder) in [(serverID, ""), (serverID, "plugins"), ("other-\(serverID)", "plugins")] {
                FilesViewMode.forget(serverID: server, folder: folder)
            }
        }

        #expect(FilesViewMode.remembered(serverID: serverID, folder: "") == nil)
        FilesViewMode.remember(.icons, serverID: serverID, folder: "")
        FilesViewMode.remember(.gallery, serverID: serverID, folder: "plugins")
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "") == .icons)
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "plugins") == .gallery)
        #expect(FilesViewMode.remembered(serverID: "other-\(serverID)", folder: "plugins") == nil)

        FilesViewMode.forget(serverID: serverID, folder: "plugins")
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "plugins") == nil)
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "") == .icons)
    }

    @Test func unknownStoredModeIsNotRemembered() {
        let serverID = "files-view-mode-invalid-\(UUID().uuidString)"
        let key = "files.view:\(serverID):world"
        defer { UserDefaults.standard.removeObject(forKey: key) }

        UserDefaults.standard.set("unknown", forKey: key)
        #expect(FilesViewMode.remembered(serverID: serverID, folder: "world") == nil)
    }
}
