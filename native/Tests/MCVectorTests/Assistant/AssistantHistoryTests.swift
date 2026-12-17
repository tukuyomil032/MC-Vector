// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import Foundation
import MCVectorAssistant
import Testing

@testable import MCVector

@MainActor
struct AssistantHistoryTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()
    private static let now = ISO8601DateFormatter().date(from: "2026-12-17T12:00:00+09:00")!

    private static func summary(
        _ title: String, hoursAgo: Double, pinned: Bool = false, activity: AssistantThreadActivity = .idle
    ) -> AssistantThreadSummary {
        AssistantThreadSummary(
            id: UUID(), title: title, preview: "last \(title)", updatedAt: now.addingTimeInterval(-hoursAgo * 3_600),
            provider: .codex, isPinned: pinned, activity: activity)
    }

    @Test func sectionsComeInOrderWithTheirKeys() {
        let sections = AssistantHistoryList.sections(
            [
                Self.summary("old", hoursAgo: 24 * 30), Self.summary("now", hoursAgo: 1),
                Self.summary("pinned", hoursAgo: 24 * 40, pinned: true), Self.summary("yesterday", hoursAgo: 20),
            ], now: Self.now, calendar: Self.calendar)
        #expect(sections.map(\.id) == ["pinned", "today", "yesterday", "older"])
        #expect(sections.map { $0.items.map(\.title) } == [["pinned"], ["now"], ["yesterday"], ["old"]])
        #expect(sections.allSatisfy { $0.title == L10n.t("native.assistant.history.section.\($0.id)") })
    }

    @Test func noConversationsMeansNoSections() {
        #expect(AssistantHistoryList.sections([], now: Self.now, calendar: Self.calendar).isEmpty)
    }

    @Test func anItemCarriesTheSummary() {
        let summary = Self.summary("Backups", hoursAgo: 2, pinned: true, activity: .awaitingApproval)
        let item = AssistantHistoryList.item(summary)
        #expect(item.id == summary.id)
        #expect(item.title == "Backups")
        #expect(item.preview == "last Backups")
        #expect(item.updatedAt == summary.updatedAt)
        #expect(item.provider == .codex)
        #expect(item.isPinned)
        #expect(item.activity == .awaitingApproval)
    }

    @Test func anUntitledConversationReadsInTheAppsLanguage() {
        let item = AssistantHistoryList.item(Self.summary(ChatThread.untitled, hoursAgo: 0))
        #expect(item.title == L10n.t("native.assistant.history.untitled"))
    }

    @Test func everyActivityMapsToTheListsOwn() {
        #expect(AssistantHistoryList.activity(.idle) == .idle)
        #expect(AssistantHistoryList.activity(.working) == .working)
        #expect(AssistantHistoryList.activity(.awaitingApproval) == .awaitingApproval)
    }
}
