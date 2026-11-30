// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("ToastHUD")
@MainActor
struct ToastHUDTests {
    static let kinds: [FeedbackCenter.ToastKind] = [.success, .info, .warning, .error]

    @Test func eachKindHasItsOwnColor() {
        #expect(ToastHUD.tint(.success) == .green)
        #expect(ToastHUD.tint(.info) == .accentColor)
        #expect(ToastHUD.tint(.warning) == .orange)
        #expect(ToastHUD.tint(.error) == .red)
    }

    @Test func eachKindHasItsOwnSymbol() {
        let symbols = Self.kinds.map(\.symbol)
        #expect(Set(symbols).count == Self.kinds.count)
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test func clickingTheToastDismissesIt() {
        let feedback = FeedbackCenter()
        feedback.toast(.success, "Saved")
        #expect(feedback.toast != nil)
        feedback.dismissToast()
        #expect(feedback.toast == nil)
    }
}
