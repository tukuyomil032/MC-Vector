// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI
import Testing

@testable import MCVector

/// PromptField inside the sheet that uses it: what is selected, and Return and Escape.
@Suite("PromptField")
@MainActor
struct PromptFieldTests {
    /// The sheet in a window that is not on screen, so the test takes no focus.
    private func sheet(
        _ value: String, selectsBaseName: Bool, finish: @escaping (String?) -> Void = { _ in }
    ) async throws -> (window: NSWindow, field: NSTextField) {
        let request = FeedbackCenter.PromptRequest(
            title: "Rename", label: "Name", defaultValue: value, confirmLabel: "Rename",
            selectsBaseName: selectsBaseName, resolve: { _ in })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PromptSheet(request: request, finish: finish))
        window.layoutIfNeeded()
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        return (window, try #require(window.contentView.flatMap(find)))
    }

    /// The system can give the field its focus after the sheet is up, which selects everything.
    @Test func aRenameKeepsItsSelectionWheneverTheFieldGetsTheFocus() async throws {
        let (window, field) = try await sheet("server.properties", selectsBaseName: true)
        for _ in 0..<2 {
            window.makeFirstResponder(nil)
            #expect(window.makeFirstResponder(field))
            #expect(field.currentEditor()?.selectedRange == NSRange(location: 0, length: 6))
        }
    }

    @Test func anotherPromptSelectsEverything() async throws {
        let (window, field) = try await sheet("server.properties", selectsBaseName: false)
        window.makeFirstResponder(nil)
        #expect(window.makeFirstResponder(field))
        #expect(field.currentEditor()?.selectedRange == NSRange(location: 0, length: 17))
    }

    @Test func returnSubmitsTheTextAndEscapeCancels() async throws {
        var results: [String?] = []
        let (window, field) = try await sheet("notes.txt", selectsBaseName: true) { results.append($0) }
        #expect(window.makeFirstResponder(field))
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.insertText("todo", replacementRange: editor.selectedRange())
        #expect(field.stringValue == "todo.txt")
        // The sheet reads the new text on its next update.
        try await Task.sleep(for: .milliseconds(50))
        editor.doCommand(by: #selector(NSResponder.insertNewline))
        editor.doCommand(by: #selector(NSResponder.cancelOperation))
        #expect(results == ["todo.txt", nil])
    }
}
