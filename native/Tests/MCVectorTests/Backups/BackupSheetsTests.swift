// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("BackupSheets")
struct BackupSheetsTests {
    // MARK: Create

    @Test func anEmptyFieldUsesTheNameTheSheetShows() {
        #expect(CreateBackupSheet.fileName(typed: "", fallback: "shown.zip") == "shown.zip")
        #expect(CreateBackupSheet.fileName(typed: " \t", fallback: "shown.zip") == "shown.zip")
        #expect(CreateBackupSheet.fileName(typed: "mine", fallback: "shown.zip") == "mine")
    }

    @Test func durationsShowMinutesAndSeconds() {
        #expect(CreateBackupSheet.duration(65_000, language: "en").contains("1"))
        #expect(CreateBackupSheet.duration(65_000, language: "en").contains("5"))
        #expect(CreateBackupSheet.duration(0, language: "en").contains("0"))
    }

    @Test func durationsDifferByLanguage() {
        #expect(
            CreateBackupSheet.duration(65_000, language: "en") != CreateBackupSheet.duration(65_000, language: "ja"))
    }

    // MARK: Tags

    @Test func aTagIsTrimmedAndAdded() {
        #expect(BackupTagsSheet.adding("  weekly ", to: ["daily"]) == ["daily", "weekly"])
    }

    @Test func emptyAndRepeatedTagsAreRefused() {
        #expect(BackupTagsSheet.adding("   ", to: []) == nil)
        #expect(BackupTagsSheet.adding("", to: ["a"]) == nil)
        #expect(BackupTagsSheet.adding(" daily", to: ["daily"]) == nil)
    }

    @Test func tagsKeepTheirCase() {
        #expect(BackupTagsSheet.adding("Daily", to: ["daily"]) == ["daily", "Daily"])
    }
}
