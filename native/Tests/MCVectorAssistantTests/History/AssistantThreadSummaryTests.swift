// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import MCVectorAssistant
import Testing

struct AssistantThreadSummaryTests {
    @Test func groupsPinnedAndCalendarDaysAcrossMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // The following period crosses the spring clock change.
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10)))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let week = try #require(calendar.date(byAdding: .day, value: -7, to: today))
        let older = summary(at: week.addingTimeInterval(-1))
        let pinnedOlder = summary(at: older.updatedAt, pinned: true)
        let pinnedToday = summary(at: today, pinned: true)
        let todayNewest = summary(at: today.addingTimeInterval(20))
        let todayBoundary = summary(at: today)
        let justBeforeToday = summary(at: today.addingTimeInterval(-1))
        let yesterdayBoundary = summary(at: yesterday)
        let justBeforeYesterday = summary(at: yesterday.addingTimeInterval(-1))
        let weekBoundary = summary(at: week)

        let sections = AssistantThreadGrouping.sections(
            [
                justBeforeToday, pinnedOlder, older, todayBoundary, weekBoundary, yesterdayBoundary,
                pinnedToday, justBeforeYesterday, todayNewest,
            ],
            now: today.addingTimeInterval(120), calendar: calendar)
        #expect(sections.map(\.section) == [.pinned, .today, .yesterday, .previous7Days, .older])
        #expect(
            sections.map(\.threads) == [
                [pinnedToday, pinnedOlder], [todayNewest, todayBoundary], [justBeforeToday, yesterdayBoundary],
                [justBeforeYesterday, weekBoundary], [older],
            ])
    }

    @Test func emptySectionsAreOmitted() {
        let now = Date(timeIntervalSince1970: 10_000)
        let calendar = Calendar(identifier: .gregorian)
        let thread = summary(at: now)
        #expect(AssistantThreadGrouping.sections([], now: now, calendar: calendar).isEmpty)
        let sections = AssistantThreadGrouping.sections([thread], now: now, calendar: calendar)
        #expect(sections.map(\.section) == [.today])
        #expect(sections.map(\.threads) == [[thread]])
    }

    @Test func matchesTitleAndPreviewIgnoringCaseAndDiacritics() {
        var thread = summary(at: .now)
        thread.title = "Café server"
        thread.preview = "Adjust the résumé"
        #expect(AssistantThreadGrouping.matches(thread, query: "CAFE"))
        #expect(AssistantThreadGrouping.matches(thread, query: " resume "))
        #expect(AssistantThreadGrouping.matches(thread, query: " "))
        #expect(!AssistantThreadGrouping.matches(thread, query: "missing"))
    }

    private func summary(at date: Date, pinned: Bool = false) -> AssistantThreadSummary {
        AssistantThreadSummary(
            id: UUID(), title: "Chat", preview: "", updatedAt: date,
            provider: .codex, isPinned: pinned, activity: .idle)
    }
}
