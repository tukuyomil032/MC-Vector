// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("SettingsKit")
@MainActor
struct SettingsKitTests {
    @Test(arguments: [(0.0, 0.0), (180.0, 0.5), (360.0, 0.0), (-90.0, 0.75), (725.0, 5.0 / 360), (-360.0, 0.0)])
    func huesWrapIntoZeroToOne(degrees: Double, expected: Double) {
        #expect(abs(SettingsTint.unit(degrees) - expected) < 1e-9)
    }

    @Test(arguments: [-1000.0, -1, 0, 359.999, 360, 1e6])
    func huesAreAlwaysInRange(degrees: Double) {
        let unit = SettingsTint.unit(degrees)
        #expect(unit >= 0 && unit < 1)
    }

    @Test func namedTintsUseDistinctHuesAndDefaultSaturation() {
        let tints: [SettingsTint] = [.blue, .indigo, .purple, .pink, .red, .orange, .yellow, .green, .teal]
        #expect(Set(tints.map(\.hue)).count == tints.count)
        #expect(tints.allSatisfy { $0.saturation == 0.6 })
        #expect(SettingsTint.graphite.saturation < 0.1)
        #expect(SettingsTint.brown.saturation == 0.35)
    }

    @Test func aRowByKeyUsesTheKeyForItsTitleAndHelp() {
        let row = SettingsRow(key: "test.row.key") { EmptyControl() }
        #expect(row.title == "test.row.key")
        #expect(row.description == nil)
    }
}

private struct EmptyControl: View {
    var body: some View { EmptyView() }
}
