// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("FilesGrouping")
struct FilesGroupingTests {
    @Test func noGroupingReturnsOneUntitledSectionEvenForEmptyRows() {
        let rows = [Fixtures.row("a.txt"), Fixtures.row("b.yml")]
        let sections = FilesGrouping.none.sections(rows) { _ in nil }

        #expect(sections.count == 1)
        #expect(sections[0].id == "all")
        #expect(sections[0].title.isEmpty)
        #expect(sections[0].rows == rows)
        #expect(FilesGrouping.none.sections([]) { _ in nil }.map(\.id) == ["all"])
    }

    @Test func kindGroupingUsesTheIconKindAndKeepsRowsWithinEachSectionOrdered() {
        let rows = [
            Fixtures.row("z.txt"),
            Fixtures.row("b.yml"),
            Fixtures.row("a.txt"),
            Fixtures.row("logs", directory: true),
            Fixtures.row("paper.jar"),
        ]
        let sections = FilesGrouping.kind.sections(rows) { _ in nil }

        #expect(sections.map(\.id) == ["folder", "config", "java", "text"])
        #expect(sections.first(where: { $0.id == "text" })?.rows.map(\.name) == ["z.txt", "a.txt"])
        #expect(sections.flatMap(\.rows).count == rows.count)
        #expect(FilesGrouping.kind.sections([]) { _ in nil }.isEmpty)
    }

    @Test func sizeGroupingUsesTheExactSmallAndMediumBoundaries() {
        let rows = [
            Fixtures.row("folder", directory: true),
            Fixtures.row("one-byte.txt", size: 1),
            Fixtures.row("below-medium.txt", size: 999_999),
            Fixtures.row("one-megabyte.txt", size: 1_000_000),
            Fixtures.row("below-large.txt", size: 99_999_999),
            Fixtures.row("one-hundred-megabytes.txt", size: 100_000_000),
        ]
        let sections = FilesGrouping.size.sections(rows) { _ in nil }

        #expect(sections.map(\.id) == ["folders", "small", "medium", "large"])
        #expect(sections[0].rows.map(\.name) == ["folder"])
        #expect(sections[1].rows.map(\.name) == ["one-byte.txt", "below-medium.txt"])
        #expect(sections[2].rows.map(\.name) == ["one-megabyte.txt", "below-large.txt"])
        #expect(sections[3].rows.map(\.name) == ["one-hundred-megabytes.txt"])
    }

    @Test func modifiedGroupingUsesCalendarDayAndAgeBoundaries() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let calendar = Calendar.current
        // Halfway between midnight and now: still today, and never after now, in
        // any time zone. (Noon of today was after now in UTC, which made a
        // 7-day-old file 6 days and 20 hours old there.)
        let midnight = calendar.startOfDay(for: now)
        let today = midnight.addingTimeInterval(now.timeIntervalSince(midnight) / 2)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let sixDaysAgo = try #require(calendar.date(byAdding: .day, value: -6, to: today))
        let sevenDaysAgo = try #require(calendar.date(byAdding: .day, value: -7, to: today))
        let twentyNineDaysAgo = try #require(calendar.date(byAdding: .day, value: -29, to: today))
        let thirtyDaysAgo = try #require(calendar.date(byAdding: .day, value: -30, to: today))
        func row(_ name: String, modified: Date) -> FileRow {
            Fixtures.row(name, modified: UInt64(modified.timeIntervalSince1970))
        }
        let rows = [
            row("older.txt", modified: thirtyDaysAgo),
            row("month.txt", modified: twentyNineDaysAgo),
            row("week.txt", modified: sevenDaysAgo),
            row("yesterday.txt", modified: yesterday),
            row("today.txt", modified: today),
            row("six-days.txt", modified: sixDaysAgo),
        ]

        let sections = FilesGrouping.modified.sections(rows, folderSizes: { _ in nil }, now: now)

        #expect(sections.map(\.id) == ["today", "yesterday", "week", "month", "older"])
        #expect(
            sections.map { $0.rows.map(\.name) } == [
                ["today.txt"], ["yesterday.txt"], ["six-days.txt"], ["month.txt", "week.txt"], ["older.txt"],
            ])
    }

    @Test func kindGroupingCoversEveryKindGroup() {
        struct KindCase {
            let name: String
            let directory: Bool
            let expected: FileKindGroup
        }
        let cases: [KindCase] = [
            KindCase(name: "folder", directory: true, expected: .folder),
            KindCase(name: "paper.yml", directory: false, expected: .config),
            KindCase(name: "latest.log", directory: false, expected: .log),
            KindCase(name: "plugin.java", directory: false, expected: .java),
            KindCase(name: "backup.zip", directory: false, expected: .archive),
            KindCase(name: "map.png", directory: false, expected: .image),
            KindCase(name: "level.dat", directory: false, expected: .minecraft),
            KindCase(name: "run.sh", directory: false, expected: .script),
            KindCase(name: "readme.md", directory: false, expected: .text),
            KindCase(name: "source.rs", directory: false, expected: .code),
            KindCase(name: "data.unknown", directory: false, expected: .other),
        ]

        for item in cases {
            #expect(
                FileKindGroup(Fixtures.row(item.name, directory: item.directory)) == item.expected,
                "\(item.name)")
        }
    }
}
