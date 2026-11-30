// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("PluginReadmeView")
@MainActor
struct PluginReadmeViewTests {
    @Test func theFragmentIsWrappedInAPage() {
        let page = PluginReadmeView.document(for: "<h1>Hello</h1>")
        #expect(page.hasPrefix("<!doctype html>"))
        #expect(page.contains("<body><h1>Hello</h1></body>"))
        #expect(page.contains("<meta charset=\"utf-8\">"))
    }

    @Test func scriptsAndRemoteStylesAreBlocked() {
        let page = PluginReadmeView.document(for: "")
        #expect(page.contains("Content-Security-Policy"))
        #expect(page.contains("default-src 'none'"))
        #expect(!page.contains("script-src"))
    }

    @Test func thePageFollowsTheSystemAppearance() {
        #expect(PluginReadmeView.document(for: "").contains("color-scheme: light dark"))
    }
}
