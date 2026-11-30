// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

@Suite("Automatic backup schedule")
struct AutoBackupScheduleTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Wednesday 2026-11-18 10:00 UTC.
    private var now: Date {
        date(2026, 11, 18, 10)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// (month, day, hour, minute) of each run, in the test calendar.
    private func parts(_ runs: [Date]) -> [[Int]] {
        runs.map {
            [
                calendar.component(.month, from: $0), calendar.component(.day, from: $0),
                calendar.component(.hour, from: $0), calendar.component(.minute, from: $0),
            ]
        }
    }

    // MARK: Interval

    @Test func intervalCountsFromNow() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .interval, intervalMinutes: 30, weekday: 0, time: "03:00", from: now, count: 3, calendar: calendar)
        #expect(runs == [1, 2, 3].map { now.addingTimeInterval(Double($0) * 1800) })
    }

    @Test func aZeroIntervalStillWaitsAMinute() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .interval, intervalMinutes: 0, weekday: 0, time: "03:00", from: now, count: 1, calendar: calendar)
        #expect(runs == [now.addingTimeInterval(60)])
    }

    // MARK: Daily

    @Test func dailyRunsAtTheTimeFromTomorrowWhenTodayHasPassed() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:30", from: now, count: 2, calendar: calendar)
        #expect(runs.map { calendar.component(.day, from: $0) } == [19, 20])
        #expect(
            runs.allSatisfy { calendar.component(.hour, from: $0) == 3 && calendar.component(.minute, from: $0) == 30 })
    }

    @Test func aRunDueExactlyNowIsNotRepeated() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:30", from: date(2026, 11, 18, 3, 30),
            count: 1, calendar: calendar)
        #expect(runs == [date(2026, 11, 19, 3, 30)])
    }

    @Test func aTimeWithoutMinutesRunsOnTheHour() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "07", from: now, count: 2, calendar: calendar)
        #expect(parts(runs) == [[11, 19, 7, 0], [11, 20, 7, 0]])
    }

    @Test func anUnreadableTimeFallsBackToThreeAM() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "later", from: now, count: 2, calendar: calendar)
        #expect(parts(runs) == [[11, 19, 3, 0], [11, 20, 3, 0]])
    }

    @Test func dailyRunsCrossTheEndOfTheYear() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:00", from: date(2026, 12, 31, 23),
            count: 2, calendar: calendar)
        #expect(runs == [date(2027, 1, 1, 3), date(2027, 1, 2, 3)])
    }

    @Test func dailyRunsFollowTheCalendarsTimeZone() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 10:00 UTC is 19:00 in Tokyo, so the next 03:00 Tokyo is the 19th, 18:00 UTC on the 18th.
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:00", from: now, count: 1, calendar: tokyo)
        #expect(runs == [date(2026, 11, 18, 18)])
    }

    // MARK: Weekly

    @Test func weeklyRunsOnTheWeekday() {
        // 5 = Friday.
        let runs = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 5, time: "12:00", from: now, count: 2, calendar: calendar)
        #expect(runs.map { calendar.component(.day, from: $0) } == [20, 27])
    }

    @Test func weekdayZeroIsSundayAndSevenIsSundayToo() {
        let sunday = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 0, time: "12:00", from: now, count: 2, calendar: calendar)
        let seven = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 7, time: "12:00", from: now, count: 2, calendar: calendar)
        #expect(parts(sunday) == [[11, 22, 12, 0], [11, 29, 12, 0]])
        #expect(seven == sunday)
    }

    @Test func weekdaySixIsSaturday() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 6, time: "12:00", from: now, count: 2, calendar: calendar)
        #expect(parts(runs) == [[11, 21, 12, 0], [11, 28, 12, 0]])
    }

    @Test func aWeeklyRunEarlierTodayMovesToNextWeek() {
        // Sunday 22 November, 13:00: the 12:00 run of today has passed.
        let runs = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 0, time: "12:00", from: date(2026, 11, 22, 13),
            count: 2, calendar: calendar)
        #expect(parts(runs) == [[11, 29, 12, 0], [12, 6, 12, 0]])
    }

    @Test func aWeeklyRunLaterTodayIsTheFirstRun() {
        // Sunday 22 November, 10:00: the 12:00 run of today is still ahead.
        let runs = AutoBackupSchedule.nextRuns(
            type: .weekly, intervalMinutes: 60, weekday: 0, time: "12:00", from: date(2026, 11, 22, 10),
            count: 1, calendar: calendar)
        #expect(parts(runs) == [[11, 22, 12, 0]])
    }

    // MARK: Count

    @Test func noRunsAreAskedForWithoutACount() {
        for type in [AutoBackupScheduleType.interval, .daily, .weekly] {
            let runs = AutoBackupSchedule.nextRuns(
                type: type, intervalMinutes: 30, weekday: 0, time: "03:00", from: now, count: 0, calendar: calendar)
            #expect(runs.isEmpty, "\(type)")
        }
    }

    @Test func theCountIsHonouredAndRunsAreAscending() {
        let runs = AutoBackupSchedule.nextRuns(
            type: .daily, intervalMinutes: 60, weekday: 0, time: "03:00", from: now, count: 5, calendar: calendar)
        #expect(runs.count == 5)
        #expect(zip(runs, runs.dropFirst()).allSatisfy { $0 < $1 })
    }
}
