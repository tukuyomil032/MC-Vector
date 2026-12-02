// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("SettingsWindow")
@MainActor
struct SettingsWindowTests {
    // MARK: Switching servers

    @Test func theSameServerStays() {
        #expect(SettingsWindow.switchServer(to: "a", from: "a", isDirty: true) == .stay)
    }

    @Test func anotherServerSwitchesAtOnceWithoutChanges() {
        #expect(SettingsWindow.switchServer(to: "b", from: "a", isDirty: false) == .switchNow)
        #expect(SettingsWindow.switchServer(to: "b", from: nil, isDirty: false) == .switchNow)
    }

    @Test func unsavedChangesAskFirst() {
        #expect(SettingsWindow.switchServer(to: "b", from: "a", isDirty: true) == .ask)
    }

    // MARK: Search results

    @Test func aPageResultOnlyOpensThePage() {
        let entry = SettingsSearchEntry(page: .app(.editor), title: "Editor", section: nil, detail: nil)
        #expect(SettingsWindow.revealTitle(for: entry) == nil)
    }

    @Test func aRowResultScrollsToTheRow() {
        let entry = SettingsSearchEntry(page: .app(.editor), title: "Font Size", section: "Text", detail: nil)
        #expect(SettingsWindow.revealTitle(for: entry) == "Font Size")
    }

    // MARK: Closing with unsaved changes

    private final class Original: NSObject, NSWindowDelegate {
        var closeAsked = 0
        var allowsClose = true
        var resized = 0

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            closeAsked += 1
            return allowsClose
        }

        func windowDidResize(_ notification: Notification) { resized += 1 }
    }

    private func window() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
            backing: .buffered, defer: true)
    }

    @Test func theGuardRefusesWhenTheWindowSaysNo() {
        let window = window()
        let original = Original()
        window.delegate = original
        CloseGuard.install(on: window) { false }
        #expect(window.delegate?.windowShouldClose?(window) == false)
        #expect(original.closeAsked == 0)
    }

    @Test func theGuardAsksTheOriginalDelegateWhenAllowed() {
        let window = window()
        let original = Original()
        original.allowsClose = false
        window.delegate = original
        CloseGuard.install(on: window) { true }
        #expect(window.delegate?.windowShouldClose?(window) == false)
        #expect(original.closeAsked == 1)
    }

    @Test func withoutAnOriginalDelegateAnAllowedCloseCloses() {
        let window = window()
        CloseGuard.install(on: window) { true }
        #expect(window.delegate?.windowShouldClose?(window) == true)
    }

    @Test func installingTwiceKeepsTheFirstGuard() {
        let window = window()
        CloseGuard.install(on: window) { false }
        let first = window.delegate
        CloseGuard.install(on: window) { true }
        #expect(window.delegate === first)
        #expect(window.delegate?.windowShouldClose?(window) == false)
    }

    @Test func otherDelegateCallsReachTheOriginal() throws {
        let window = window()
        let original = Original()
        window.delegate = original
        CloseGuard.install(on: window) { true }
        // Swift 6.2 crashes building a test that calls responds(to:) through AnyObject in #expect.
        let guardObject = try #require(window.delegate as? NSObject)
        let selector = #selector(NSWindowDelegate.windowDidResize(_:))
        let responds = guardObject.responds(to: selector)
        #expect(responds)
        _ = guardObject.perform(selector, with: Notification(name: .init("x")))
        #expect(original.resized == 1)
    }
}
