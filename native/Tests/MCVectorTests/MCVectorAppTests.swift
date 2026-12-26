// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("MCVectorApp")
struct MCVectorAppTests {
    @Test func unsavedOrSavingEditsAskBeforeQuitting() {
        #expect(AppDelegate.asksToDiscardEdits(hasUnsaved: true, isSaving: false))
        #expect(AppDelegate.asksToDiscardEdits(hasUnsaved: false, isSaving: true))
        #expect(!AppDelegate.asksToDiscardEdits(hasUnsaved: false, isSaving: false))
    }

    @Test func runningServersAskBeforeQuitting() {
        #expect(AppDelegate.asksToStopServers(running: 1))
        #expect(AppDelegate.asksToStopServers(running: 3))
        #expect(!AppDelegate.asksToStopServers(running: 0))
    }

    @Test func theShellKeysAreFound() throws {
        let keys = try ShortcutScan.shortcuts(in: "MCVectorApp.swift")
        for key in ["⌘,", "⌘K", "⌃.tab", "⌃⇧.tab", "⌘;"] {
            #expect(keys.contains(key), "\(key)")
        }
    }

    /// The main window's menus share one menu bar: Shell, Files and Editor
    /// must not claim the same key. ⌘F is the one exception on purpose: the
    /// Files shortcut lives in the file browser, which is gone while the
    /// editor (and its Editor menu) shows.
    @Test func noMenuKeyIsClaimedTwiceAppWide() throws {
        let shell = try ShortcutScan.shortcuts(in: "MCVectorApp.swift")
        // FilesKit's keys, as its README lists them.
        let files = [
            "⌘D", "⌘.delete", "⌘F", "⌥⌘C", "⌘R", "⌘Y", "⌘I", "⌃⌘N", "⌥⌘V", "⇧⌘.", "⌘[", "⌘]", "⌘.upArrow",
            "⌘1", "⌘2", "⌘3", "⌘4",
        ]
        let editor = try ShortcutScan.shortcuts(in: "Files/Editor/EditorCommands.swift")
        let all = shell + files + editor
        let twice = Dictionary(grouping: all, by: { $0 }).filter { $0.value.count > 1 }.keys
        #expect(Set(twice) == ["⌘F"], "claimed twice: \(twice.sorted())")
    }

    @Test func theMenuTextsAreTranslated() {
        for key in [
            "native.menu.settings", "commandPalette.label", "native.menu.nextView", "native.menu.previousView",
            "native.serverSettings.menu", "nav.settings",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
