// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// How much of this Mac's memory the server may take: a bar of the whole
/// memory with the server's share filled in. Past three quarters the share
/// turns orange, since macOS and other apps need the rest.
struct MemoryBar: View {
    let memoryMB: UInt64

    private static let totalMB = Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576

    private var fraction: Double { Self.fraction(memoryMB, of: Self.totalMB) }
    private var isTight: Bool { Self.isTight(fraction) }

    /// The server's share of the Mac's memory, 0...1.
    nonisolated static func fraction(_ memoryMB: UInt64, of totalMB: Double) -> Double {
        min(Double(memoryMB) / max(totalMB, 1), 1)
    }

    /// Past three quarters, macOS and other apps run short.
    nonisolated static func isTight(_ fraction: Double) -> Bool { fraction > 0.75 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill((isTight ? Color.orange : Color.accentColor).gradient)
                        .frame(width: max(proxy.size.width * fraction, 8))
                }
            }
            .frame(height: 8)
            HStack {
                Text(L10n.t("native.settings.preview.memoryServer", ["size": gigabytes(Double(memoryMB))]))
                    .contentTransition(.numericText(value: Double(memoryMB)))
                Spacer()
                Text(L10n.t("native.settings.preview.memoryMac", ["size": gigabytes(Self.totalMB)]))
            }
            .font(.caption)
            .foregroundStyle(isTight ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
        .animation(Motion.standard, value: memoryMB)
        .accessibilityHidden(true)
    }

    private func gigabytes(_ megabytes: Double) -> String {
        Self.gigabytes(megabytes, language: L10n.language)
    }

    /// Megabytes as gigabytes with at most one decimal, in the app's language.
    nonisolated static func gigabytes(_ megabytes: Double, language: String) -> String {
        (megabytes / 1024).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: language)))
    }
}
