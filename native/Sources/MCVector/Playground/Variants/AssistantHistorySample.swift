// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AIAssistantUI
    import GlassKit
    import SwiftUI

    /// The conversation history in its two homes, with sample conversations: the window's
    /// sidebar beside the chat, and the panel's history popover.
    struct AssistantHistorySample: View {
        @State private var selection: UUID? = Self.items[1].id
        @State private var windowQuery = ""
        @State private var panelQuery = ""
        @State private var items = Self.items

        var body: some View {
            HStack(alignment: .top, spacing: 32) {
                labeled(playgroundText("ウインドウ: サイドバー", "Window: sidebar")) { window }
                labeled(playgroundText("パネル: 🕒 のポップオーバー", "Panel: the 🕒 popover")) { panel }
            }
        }

        private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                content()
            }
        }

        private var window: some View {
            HStack(spacing: 0) {
                list(query: $windowQuery)
                    .frame(width: 260)
                Divider()
                VStack(spacing: 12) {
                    AssistantMark(size: 44)
                    Text(verbatim: items.first { $0.id == selection }?.title ?? "")
                        .font(.title3.weight(.semibold))
                }
                .frame(width: 360)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 480)
            .background(.background.opacity(0.85), in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
        }

        private var panel: some View {
            list(query: $panelQuery)
                .frame(width: 320, height: 420)
                .glassSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }

        private func list(query: Binding<String>) -> some View {
            AssistantThreadList(
                sections: Self.sections(of: items, query: query.wrappedValue), selection: selection, query: query,
                actions: ThreadListActions(
                    select: { selection = $0 },
                    newConversation: { selection = nil },
                    rename: { id, title in update(id) { $0.title = title } },
                    delete: { id in items.removeAll { $0.id == id } },
                    setPinned: { id, pinned in update(id) { $0.isPinned = pinned } }))
        }

        private func update(_ id: UUID, _ change: (inout ThreadListItem) -> Void) {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            change(&items[index])
        }

        // MARK: Sample data

        static func sections(of items: [ThreadListItem], query: String) -> [ThreadListSection] {
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            let shown = items.filter {
                trimmed.isEmpty || $0.title.localizedStandardContains(trimmed)
                    || $0.preview.localizedStandardContains(trimmed)
            }
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: .now)
            func title(for item: ThreadListItem) -> String {
                if item.isPinned { return playgroundText("ピン留め", "Pinned") }
                if item.updatedAt >= today { return playgroundText("今日", "Today") }
                if calendar.isDateInYesterday(item.updatedAt) { return playgroundText("昨日", "Yesterday") }
                if item.updatedAt >= today.addingTimeInterval(-7 * 86_400) {
                    return playgroundText("過去 7 日", "Previous 7 Days")
                }
                return playgroundText("それより前", "Older")
            }
            var sections: [ThreadListSection] = []
            let ordered = shown.filter(\.isPinned) + shown.filter { !$0.isPinned }
            for item in ordered {
                let name = title(for: item)
                if sections.last?.title == name {
                    sections[sections.count - 1].items.append(item)
                } else {
                    sections.append(ThreadListSection(id: name, title: name, items: [item]))
                }
            }
            return sections
        }

        static let items: [ThreadListItem] = {
            let now = Date.now
            func item(
                _ ja: String, _ en: String, _ previewJA: String, _ previewEN: String, hoursAgo: Double,
                provider: ProviderKind = .claude, pinned: Bool = false, activity: ThreadListActivity = .idle
            ) -> ThreadListItem {
                ThreadListItem(
                    id: UUID(), title: playgroundText(ja, en), preview: playgroundText(previewJA, previewEN),
                    updatedAt: now.addingTimeInterval(-hoursAgo * 3_600), provider: provider, isPinned: pinned,
                    activity: activity)
            }
            return [
                item(
                    "起動時のメモリ設定", "Startup memory settings", "-Xmx を 6G に上げました。", "Raised -Xmx to 6G.",
                    hoursAgo: 30, pinned: true),
                item(
                    "EssentialsX を入れる", "Install EssentialsX", "2.21.0 をインストールしてよいですか？",
                    "May I install 2.21.0?", hoursAgo: 0.1, activity: .awaitingApproval),
                item(
                    "ラグの原因を調べる", "Find the cause of the lag", "ログの末尾を読んでいます…", "Reading the end of the log…",
                    hoursAgo: 0.3, provider: .codex, activity: .working),
                item(
                    "ホワイトリストの整理", "Tidy the whitelist", "3 人を外しました。", "Removed three players.",
                    hoursAgo: 3),
                item(
                    "毎晩のバックアップ", "Nightly backups", "午前 4 時に作るようにしました。", "Set it to run at 4 AM.",
                    hoursAgo: 26, provider: .codex),
                item(
                    "1.21.4 への更新", "Update to 1.21.4", "プラグインの対応状況をまとめました。",
                    "Summed up which plugins are ready.", hoursAgo: 80),
                item(
                    "MOTD を変える", "Change the MOTD", "色付きの MOTD にしました。", "Made the MOTD coloured.",
                    hoursAgo: 400, provider: .codex),
            ]
        }()
    }
#endif
