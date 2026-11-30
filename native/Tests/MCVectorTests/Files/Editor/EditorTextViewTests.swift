// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// What the text view forwards to its assist, and in what order.
@MainActor
private final class SpyAssist: EditorTextViewAssist {
    var calls: [String] = []
    var acceptsInline = false
    var indents = false
    var dismissesInline = false

    func acceptInlineSuggestion(in textView: EditorTextView) -> Bool {
        calls.append("accept")
        return acceptsInline
    }

    func indent(in textView: EditorTextView, outdent: Bool) -> Bool {
        calls.append(outdent ? "outdent" : "indent")
        return indents
    }

    func dismissInlineSuggestion(in textView: EditorTextView) -> Bool {
        calls.append("dismiss")
        return dismissesInline
    }

    func toggleComment(in textView: EditorTextView) { calls.append("comment") }
    func goToLine(in textView: EditorTextView) { calls.append("goToLine") }
    func mouseMoved(in textView: EditorTextView, event: NSEvent) { calls.append("moved") }
    func mouseExited(in textView: EditorTextView) { calls.append("exited") }
}

@Suite("EditorTextView")
@MainActor
struct EditorTextViewTests {
    private func editor(_ spy: SpyAssist, text: String = "") -> EditorTextView {
        let view = EditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        view.text = text
        view.assist = spy
        return view
    }

    @Test func tabAcceptsAnInlineSuggestionFirst() {
        let spy = SpyAssist()
        spy.acceptsInline = true
        editor(spy).insertTab(nil)
        #expect(spy.calls == ["accept"])
    }

    @Test func tabIndentsWhenThereIsNoSuggestion() {
        let spy = SpyAssist()
        spy.indents = true
        editor(spy).insertTab(nil)
        #expect(spy.calls == ["accept", "indent"])
    }

    @Test func tabFallsBackToATabCharacter() {
        let spy = SpyAssist()
        let view = editor(spy)
        view.insertTab(nil)
        #expect(spy.calls == ["accept", "indent"])
        #expect(view.text?.contains("\t") == true)
    }

    @Test func shiftTabOutdents() {
        let spy = SpyAssist()
        spy.indents = true
        editor(spy).insertBacktab(nil)
        #expect(spy.calls == ["outdent"])
    }

    @Test func escapeDismissesTheInlineSuggestionFirst() {
        let spy = SpyAssist()
        spy.dismissesInline = true
        editor(spy).cancelOperation(nil)
        #expect(spy.calls == ["dismiss"])
    }

    @Test func menuActionsReachTheAssist() {
        let spy = SpyAssist()
        let view = editor(spy)
        view.toggleComment(nil)
        view.goToLine(nil)
        #expect(spy.calls == ["comment", "goToLine"])
    }

    @Test func withoutAnAssistKeysStillWork() {
        let view = EditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        view.insertTab(nil)
        view.toggleComment(nil)
        #expect(view.text?.contains("\t") == true)
    }

    @Test func theHoverAreaIsReplacedNotStacked() {
        // Kept alive here: the view holds its assist weakly.
        let spy = SpyAssist()
        let view = editor(spy)
        defer { withExtendedLifetime(spy) {} }
        view.updateTrackingAreas()
        let first = view.trackingAreas.count
        view.updateTrackingAreas()
        #expect(view.trackingAreas.count == first)
    }
}
