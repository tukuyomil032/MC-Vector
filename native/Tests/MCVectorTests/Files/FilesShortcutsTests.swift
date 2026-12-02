// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// The Files keys: FilesShortcuts (no menu item) and the Files menus
/// (FilesCommands) must never register the same key twice.
@Suite("FilesShortcuts")
struct FilesShortcutsTests {
    static func filesKeys() throws -> [String] {
        try ShortcutScan.shortcuts(in: "Files/FilesShortcuts.swift")
            + ShortcutScan.shortcuts(in: "Files/FilesCommands.swift")
            + FilesViewMode.allCases.map { "⌘\($0.shortcut)" }
    }

    @Test func theScannerReadsBothForms() {
        #expect(ShortcutScan.name(key: "\"d\"", modifiers: ".command") == "⌘D")
        #expect(ShortcutScan.name(key: "\"v\"", modifiers: "[.command, .option]") == "⌥⌘V")
        #expect(ShortcutScan.name(key: ".upArrow", modifiers: ".command") == "⌘.upArrow")
    }

    @Test func theFilesKeysAreFound() throws {
        let keys = try Self.filesKeys()
        for key in ["⌘D", "⌘.delete", "⌘F", "⌥⌘C", "⌘R", "⌘Y", "⌘I", "⌃⌘N", "⌥⌘V", "⌘[", "⌘]", "⌘.upArrow"] {
            #expect(keys.contains(key), "\(key)")
        }
    }

    @Test func noKeyIsRegisteredTwice() throws {
        let keys = try Self.filesKeys()
        let twice = Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(twice.isEmpty, "registered twice: \(twice)")
    }

    @Test func clipboardAndUndoKeysAreLeftToTheResponderChain() throws {
        // ⌘C ⌘V ⌘Z must stay on the standard Edit menu so they also work in text fields.
        let keys = try Self.filesKeys()
        for key in ["⌘C", "⌘V", "⌘Z", "⇧⌘Z", "⌘A"] {
            #expect(!keys.contains(key), "\(key)")
        }
    }
}
