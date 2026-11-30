// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import SwiftUI
import Testing

@testable import MCVector

@Suite("BackupTimeline")
struct BackupTimelineTests {
    /// Gregorian on UTC, so the schedule math does not depend on the machine's zone.
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Wednesday 18 November 2026, 10:00 UTC.
    private var now: Date {
        utc.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 10))!
    }

    /// Monday 5 January 2026, 21:05 in the local zone (the formatters read the local zone).
    private var evening: Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        return local.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 21, minute: 5))!
    }

    // MARK: Runs

    @Test func theLineShowsFourRuns() {
        let runs = BackupTimeline.upcoming(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:00", from: now, calendar: utc)
        #expect(runs.count == 4)
    }

    @Test func intervalRunsAreTheNextOnesInOrder() {
        let runs = BackupTimeline.upcoming(
            type: .interval, intervalMinutes: 30, weekday: 0, time: "03:00", from: now, calendar: utc)
        #expect(runs == [1, 2, 3, 4].map { now.addingTimeInterval(Double($0) * 1800) })
    }

    @Test func aDailyLineStartsTomorrowWhenTheTimeHasPassed() {
        // 03:00 has passed today at 10:00, so the four runs are the 19th to the 22nd.
        let runs = BackupTimeline.upcoming(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:00", from: now, calendar: utc)
        #expect(runs.map { utc.component(.day, from: $0) } == [19, 20, 21, 22])
    }

    // MARK: Alignment

    @Test func theFirstLabelLeadsAndTheLastTrails() {
        #expect(BackupTimeline.labelAlignment(index: 0, count: 4) == .leading)
        #expect(BackupTimeline.labelAlignment(index: 3, count: 4) == .trailing)
    }

    @Test func theLabelsBetweenTheEndsCenter() {
        #expect(BackupTimeline.labelAlignment(index: 1, count: 4) == .center)
        #expect(BackupTimeline.labelAlignment(index: 2, count: 4) == .center)
    }

    @Test func twoLabelsLeadAndTrail() {
        #expect(BackupTimeline.labelAlignment(index: 0, count: 2) == .leading)
        #expect(BackupTimeline.labelAlignment(index: 1, count: 2) == .trailing)
    }

    @Test func aSingleLabelLeads() {
        #expect(BackupTimeline.labelAlignment(index: 0, count: 1) == .leading)
    }

    // MARK: Formats

    @Test func theDayReadsMonthDayAndWeekdayInTheLanguage() {
        let english = BackupTimeline.dayText(evening, locale: Locale(identifier: "en_US"))
        #expect(english.contains("Jan") && english.contains("5") && english.contains("Mon"), "\(english)")
        let japanese = BackupTimeline.dayText(evening, locale: Locale(identifier: "ja_JP"))
        #expect(japanese.contains("1月") && japanese.contains("5日") && japanese.contains("月"), "\(japanese)")
    }

    @Test func theTimeFollowsTheLocalesClock() {
        let english = BackupTimeline.timeText(evening, locale: Locale(identifier: "en_US"))
        #expect(english.contains("9:05") && english.contains("PM"), "\(english)")
        let japanese = BackupTimeline.timeText(evening, locale: Locale(identifier: "ja_JP"))
        #expect(japanese.contains("21:05") && !japanese.contains("PM"), "\(japanese)")
    }
}
