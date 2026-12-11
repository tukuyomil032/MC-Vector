// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AppKit
import Testing

@testable import AIAssistantUI

@MainActor
struct LinkParagraphViewTests {
    @available(macOS 26, *)
    private func view(width: CGFloat) -> LinkTextView {
        let view = LinkTextView()
        view.frame = NSRect(x: 0, y: 0, width: width, height: 100)
        view.render(NSAttributedString(string: String(repeating: "サーバーの設定を変えます。", count: 20)))
        return view
    }

    @Test func measuringAnotherWidthKeepsTheTextWrappingAtTheFrame() {
        guard #available(macOS 26, *) else { return }
        let view = view(width: 400)
        _ = view.height(forWidth: 400)
        _ = view.height(forWidth: 150)
        #expect(view.textContainer?.containerSize.width == 400)
    }

    @Test func aNarrowerWidthIsTaller() {
        guard #available(macOS 26, *) else { return }
        let view = view(width: 400)
        #expect(view.height(forWidth: 150) > view.height(forWidth: 400))
    }

    @Test func theFramesOwnHeightMatchesAfterAProbe() {
        guard #available(macOS 26, *) else { return }
        let view = view(width: 400)
        let atFrame = view.height(forWidth: 400)
        _ = view.height(forWidth: 150)
        // The shown layout is the frame's again, so its used height is the frame's height.
        guard let layout = view.layoutManager, let container = view.textContainer else {
            Issue.record("no layout")
            return
        }
        layout.ensureLayout(for: container)
        #expect(ceil(layout.usedRect(for: container).height) == atFrame)
    }

    @Test func aViewNotYetLaidOutMeasuresWithoutAFrame() {
        guard #available(macOS 26, *) else { return }
        let view = view(width: 0)
        #expect(view.height(forWidth: 200) > 0)
        #expect(view.textContainer?.containerSize.width == 200)
    }
}
