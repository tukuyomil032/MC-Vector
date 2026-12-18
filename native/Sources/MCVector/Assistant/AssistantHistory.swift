// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import MCVectorAssistant
import SwiftUI

/// The selected server's conversations: the window's sidebar and the panel's history popover.
struct AssistantHistoryList: View {
    let serverID: String?
    /// Runs after a conversation is opened or started (the popover closes itself).
    var onChoose: () -> Void = {}

    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(AssistantPresentation.self) private var assistant
    @State private var query = ""
    /// Matches in the message text too, from the store; nil while the query is empty.
    @State private var found: [AssistantThreadSummary]?

    var body: some View {
        let sessions = assistant.sessions(app: app, runtime: runtime)
        let summaries = found ?? sessions.threads(for: serverID)
        AssistantThreadList(
            sections: Self.sections(summaries, now: .now, calendar: .current),
            selection: sessions.selectedThreadID(for: serverID),
            query: $query,
            actions: ThreadListActions(
                select: { id in
                    sessions.open(threadID: id, for: serverID)
                    onChoose()
                },
                newConversation: {
                    sessions.newConversation(for: serverID)
                    onChoose()
                },
                rename: { id, title in Task { await sessions.rename(threadID: id, to: title, serverID: serverID) } },
                delete: { id in Task { await sessions.delete(threadID: id, serverID: serverID) } },
                setPinned: { id, pinned in
                    Task { await sessions.setPinned(pinned, threadID: id, serverID: serverID) }
                })
        )
        .task(id: serverID) { await sessions.refreshThreads(for: serverID) }
        .task(id: SearchKey(serverID: serverID, query: query)) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                found = nil
                return
            }
            // Waits for the typing to pause; a new keystroke cancels this task.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            found = await sessions.search(trimmed, serverID: serverID)
        }
    }

    private struct SearchKey: Equatable {
        let serverID: String?
        let query: String
    }

    /// The list's sections, titled in the app's language.
    static func sections(_ summaries: [AssistantThreadSummary], now: Date, calendar: Calendar) -> [ThreadListSection] {
        AssistantThreadGrouping.sections(summaries, now: now, calendar: calendar).map { group in
            ThreadListSection(
                id: group.section.rawValue,
                title: L10n.t("native.assistant.history.section.\(group.section.rawValue)"),
                items: group.threads.map(item))
        }
    }

    static func item(_ summary: AssistantThreadSummary) -> ThreadListItem {
        ThreadListItem(
            id: summary.id,
            title: summary.title == ChatThread.untitled ? L10n.t("native.assistant.history.untitled") : summary.title,
            preview: summary.preview, updatedAt: summary.updatedAt, provider: summary.provider,
            isPinned: summary.isPinned, activity: activity(summary.activity))
    }

    static func activity(_ activity: AssistantThreadActivity) -> ThreadListActivity {
        switch activity {
        case .idle: .idle
        case .working: .working
        case .awaitingApproval: .awaitingApproval
        }
    }
}

/// The panel's 🕒 button: the history in a popover.
struct AssistantHistoryButton: View {
    let serverID: String?
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label(L10n.t("native.assistant.history.show"), systemImage: "clock.arrow.circlepath")
        }
        .help(L10n.t("native.assistant.history.show"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            AssistantHistoryList(serverID: serverID) { isPresented = false }
                .frame(width: 320, height: 440)
        }
    }
}

/// The panel's ＋ button and the window's: a new conversation with the selected server.
struct AssistantNewConversationButton: View {
    let serverID: String?

    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(AssistantPresentation.self) private var assistant

    var body: some View {
        Button {
            assistant.sessions(app: app, runtime: runtime).newConversation(for: serverID)
        } label: {
            Label(L10n.t("native.assistant.history.new"), systemImage: "square.and.pencil")
        }
        .help(L10n.t("native.assistant.history.new"))
    }
}
