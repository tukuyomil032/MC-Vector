// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation

public enum AssistantThreadActivity: Sendable, Hashable {
    case idle, working, awaitingApproval
}

public struct AssistantThreadSummary: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var preview: String
    public var updatedAt: Date
    public var provider: ProviderKind
    public var isPinned: Bool
    public var activity: AssistantThreadActivity

    public init(
        id: UUID, title: String, preview: String, updatedAt: Date, provider: ProviderKind,
        isPinned: Bool, activity: AssistantThreadActivity
    ) {
        self.id = id
        self.title = title
        self.preview = preview
        self.updatedAt = updatedAt
        self.provider = provider
        self.isPinned = isPinned
        self.activity = activity
    }
}

public enum AssistantThreadSection: String, CaseIterable, Sendable {
    case pinned, today, yesterday, previous7Days, older
}

public enum AssistantThreadGrouping {
    public static func sections(_ threads: [AssistantThreadSummary], now: Date, calendar: Calendar)
        -> [(section: AssistantThreadSection, threads: [AssistantThreadSummary])]
    {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let week = calendar.date(byAdding: .day, value: -7, to: today) ?? yesterday
        var groups: [AssistantThreadSection: [AssistantThreadSummary]] = [:]
        for thread in threads.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let section: AssistantThreadSection
            if thread.isPinned {
                section = .pinned
            } else if thread.updatedAt >= today {
                section = .today
            } else if thread.updatedAt >= yesterday {
                section = .yesterday
            } else if thread.updatedAt >= week {
                section = .previous7Days
            } else {
                section = .older
            }
            groups[section, default: []].append(thread)
        }
        return AssistantThreadSection.allCases.compactMap { section in
            groups[section].map { (section, $0) }
        }
    }

    public static func matches(_ thread: AssistantThreadSummary, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty
            || [thread.title, thread.preview].contains {
                $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
    }
}
