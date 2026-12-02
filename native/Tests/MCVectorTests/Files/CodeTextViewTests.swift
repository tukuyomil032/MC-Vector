// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import STTextView
import Testing

@testable import MCVector

@Suite("CodeTextView")
@MainActor
struct CodeTextViewTests {
    private func style(
        theme: String = "xcode", dark: Bool = false, size: Double = 13, wrap: Bool = false, invisibles: Bool = false
    ) -> CodeTextView.Style {
        CodeTextView.Style(themeID: theme, isDark: dark, fontSize: size, wrapLines: wrap, showInvisibles: invisibles)
    }

    private func textView() throws -> (EditorTextView, NSScrollView) {
        let scrollView = EditorTextView.scrollableTextView()
        let textView = try #require(scrollView.documentView as? EditorTextView)
        textView.showsLineNumbers = true
        return (textView, scrollView)
    }

    @Test func theThemeKeyNamesThemeAndAppearance() {
        #expect(style(theme: "nord", dark: true).themeKey == "nord-true")
        #expect(style(theme: "nord", dark: false).themeKey != style(theme: "nord", dark: true).themeKey)
    }

    @Test func stylesCompareByEverySetting() {
        #expect(style() == style())
        #expect(style() != style(size: 14))
        #expect(style() != style(wrap: true))
        #expect(style() != style(invisibles: true))
    }

    @Test func withoutBundledThemesThePaletteFallsBack() {
        // The test bundle has no EditorThemes folder.
        #expect(style().palette.tokens.isEmpty)
    }

    @Test func applyingSetsTheFontAndColors() throws {
        let (textView, scrollView) = try textView()
        CodeTextView.apply(style(size: 17), to: textView, scrollView: scrollView)
        #expect(textView.font.pointSize == 17)
        #expect(textView.font.isFixedPitch)
        #expect(scrollView.drawsBackground)
    }

    @Test func wrappingTurnsHorizontalResizingOff() throws {
        let (textView, scrollView) = try textView()
        CodeTextView.apply(style(wrap: true), to: textView, scrollView: scrollView)
        #expect(!textView.isHorizontallyResizable)
        CodeTextView.apply(style(wrap: false), to: textView, scrollView: scrollView)
        #expect(textView.isHorizontallyResizable)
    }

    @Test func invisiblesFollowTheSetting() throws {
        let (textView, scrollView) = try textView()
        CodeTextView.apply(style(invisibles: true), to: textView, scrollView: scrollView)
        #expect(textView.showsInvisibleCharacters)
        CodeTextView.apply(style(invisibles: false), to: textView, scrollView: scrollView)
        #expect(!textView.showsInvisibleCharacters)
    }

    @Test func lineNumbersAreTwoPointsSmallerButNeverUnderNine() throws {
        let (textView, scrollView) = try textView()
        CodeTextView.apply(style(size: 15), to: textView, scrollView: scrollView)
        #expect(textView.gutterView?.font.pointSize == 13)
        CodeTextView.apply(style(size: 9), to: textView, scrollView: scrollView)
        #expect(textView.gutterView?.font.pointSize == 9)
    }

    @Test func theViewAlwaysTakesTheOfferedSize() {
        #expect(
            CodeTextView.sizeThatFits(width: 300, height: 200) == CGSize(width: 300, height: 200))
        #expect(CodeTextView.sizeThatFits(width: nil, height: nil) == CGSize(width: 480, height: 320))
    }
}
