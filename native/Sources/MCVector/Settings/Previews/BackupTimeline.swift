// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The next automatic backups on a line, so a schedule reads at a glance.
/// It follows the schedule fields as they are edited.
struct BackupTimeline: View {
    let type: AutoBackupScheduleType
    let intervalMinutes: UInt32
    let weekday: UInt8
    let time: String

    @Environment(\.locale) private var locale

    private var runs: [Date] {
        Self.upcoming(type: type, intervalMinutes: intervalMinutes, weekday: weekday, time: time, from: .now)
    }

    /// How many runs the line shows.
    nonisolated static let runCount = 4

    /// The next runs of a schedule after `now`, as the line shows them.
    nonisolated static func upcoming(
        type: AutoBackupScheduleType, intervalMinutes: UInt32, weekday: UInt8, time: String,
        from now: Date, calendar: Calendar = .current
    ) -> [Date] {
        AutoBackupSchedule.nextRuns(
            type: type, intervalMinutes: intervalMinutes, weekday: weekday, time: time, from: now,
            count: runCount, calendar: calendar)
    }

    /// A label sits under its dot: the first leads, the last trails, the ones between center.
    nonisolated static func labelAlignment(index: Int, count: Int) -> HorizontalAlignment {
        index == 0 ? .leading : index == count - 1 ? .trailing : .center
    }

    /// The day under a run, such as "Jan 5 Mon", in the locale's words and order.
    nonisolated static func dayText(_ date: Date, locale: Locale) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated).locale(locale))
    }

    /// The time of a run, such as "9:05 AM" or "9:05", in the locale's clock.
    nonisolated static func timeText(_ date: Date, locale: Locale) -> String {
        date.formatted(.dateTime.hour().minute().locale(locale))
    }

    var body: some View {
        let runs = runs
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Capsule().fill(.quaternary).frame(height: 3)
                HStack {
                    ForEach(Array(runs.enumerated()), id: \.offset) { index, _ in
                        if index > 0 { Spacer(minLength: 0) }
                        Circle()
                            .fill(index == 0 ? Color.accentColor : Color.accentColor.opacity(0.45))
                            .frame(width: 10, height: 10)
                            .overlay { Circle().strokeBorder(.background, lineWidth: 2) }
                    }
                }
            }
            HStack(alignment: .top) {
                ForEach(Array(runs.enumerated()), id: \.offset) { index, date in
                    if index > 0 { Spacer(minLength: 4) }
                    VStack(alignment: Self.labelAlignment(index: index, count: runs.count), spacing: 1) {
                        Text(verbatim: Self.dayText(date, locale: locale))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: Self.timeText(date, locale: locale))
                            .font(.caption.weight(index == 0 ? .semibold : .regular))
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .animation(Motion.standard, value: runs)
        .accessibilityHidden(true)
    }
}
