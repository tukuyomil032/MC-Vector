// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// The Editor menu: its keys are unique, and every text action it sends
/// down the responder chain is one EditorTextView answers.
@Suite("EditorCommands")
@MainActor
struct EditorCommandsTests {
    @Test func noKeyIsRegisteredTwice() throws {
        let keys = try ShortcutScan.shortcuts(in: "Files/Editor/EditorCommands.swift")
        #expect(keys.count == 12)
        let twice = Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(twice.isEmpty, "registered twice: \(twice)")
    }

    @Test func theEditorKeysAreFound() throws {
        let keys = try ShortcutScan.shortcuts(in: "Files/Editor/EditorCommands.swift")
        for key in ["⌘F", "⌥⌘F", "⌘G", "⇧⌘G", "⌃ ", "⌘/", "⌘L", "⌥⌘W", "⌥⌘I", "⌘+", "⌘-", "⌘0"] {
            #expect(keys.contains(key), "\(key)")
        }
    }

    @Test func theTextActionsReachTheEditor() {
        let view = EditorTextView()
        for action in [
            #selector(EditorTextView.showCompletions(_:)), #selector(EditorTextView.toggleComment(_:)),
            #selector(EditorTextView.goToLine(_:)), #selector(NSResponder.performTextFinderAction(_:)),
        ] {
            #expect(view.responds(to: action), "\(action)")
        }
    }

    @Test func theMenuTextsAreTranslated() {
        for key in [
            "native.editor.menu", "native.editor.menu.find", "native.editor.menu.replace",
            "native.editor.menu.findNext", "native.editor.menu.findPrevious", "native.editor.menu.suggestions",
            "native.editor.menu.comment", "native.editor.menu.goToLine", "native.editor.menu.zoomIn",
            "native.editor.menu.zoomOut", "native.editor.menu.actualSize",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
