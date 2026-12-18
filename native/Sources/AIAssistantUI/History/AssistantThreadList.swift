// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): the sidebar's thread rows, rename and delete popovers and day headers, cut down to one server's conversation history for macOS 15 and later; no projects, helpers, settling, archive or drag reordering. Not the original Droppy Code.
import AIAssistantCore
import AppKit
import SwiftUI

/// What a conversation in the history is doing right now.
public enum ThreadListActivity: Sendable, Hashable {
    case idle, working, awaitingApproval
}

/// One conversation in the history list, as the host summarizes it.
public struct ThreadListItem: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    /// The last message, on one line (the list's search matches it too).
    public var preview: String
    public var updatedAt: Date
    public var provider: ProviderKind
    public var isPinned: Bool
    public var activity: ThreadListActivity

    public init(
        id: UUID, title: String, preview: String, updatedAt: Date, provider: ProviderKind, isPinned: Bool,
        activity: ThreadListActivity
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

/// A run of conversations under one header ("Pinned", "Today"…), titled by the host.
public struct ThreadListSection: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var items: [ThreadListItem]

    public init(id: String, title: String, items: [ThreadListItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// What the list asks the host to do.
public struct ThreadListActions {
    public var select: @MainActor (UUID) -> Void
    public var newConversation: @MainActor () -> Void
    public var rename: @MainActor (UUID, String) -> Void
    public var delete: @MainActor (UUID) -> Void
    public var setPinned: @MainActor (UUID, Bool) -> Void

    public init(
        select: @escaping @MainActor (UUID) -> Void,
        newConversation: @escaping @MainActor () -> Void,
        rename: @escaping @MainActor (UUID, String) -> Void,
        delete: @escaping @MainActor (UUID) -> Void,
        setPinned: @escaping @MainActor (UUID, Bool) -> Void
    ) {
        self.select = select
        self.newConversation = newConversation
        self.rename = rename
        self.delete = delete
        self.setPinned = setPinned
    }
}

/// A server's conversations: search, a new-conversation button and the rows under their
/// day headers. Shown as the window's sidebar and in the panel's history popover.
public struct AssistantThreadList: View {
    let sections: [ThreadListSection]
    let selection: UUID?
    @Binding var query: String
    let actions: ThreadListActions

    @State private var renaming: UUID?
    @State private var deleting: UUID?

    public init(
        sections: [ThreadListSection], selection: UUID?, query: Binding<String>, actions: ThreadListActions
    ) {
        self.sections = sections
        self.selection = selection
        _query = query
        self.actions = actions
    }

    public var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SidebarSearchField(text: $query, prompt: t("native.assistant.history.search", "Search conversations"))
                Button(action: actions.newConversation) {
                    RowAccessoryIcon("square.and.pencil")
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: t("native.assistant.history.new", "New conversation")))
                .accessibilityLabel(Text(verbatim: t("native.assistant.history.new", "New conversation")))
            }
            .padding(.horizontal, 8)
            if sections.isEmpty {
                empty
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                            ThreadListHeader(title: section.title, isFirst: index == 0)
                            ForEach(section.items) { item in
                                row(item)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.automatic)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var empty: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView(
                t("native.assistant.history.empty", "No conversations yet"),
                systemImage: "bubble.left.and.bubble.right",
                description: Text(
                    verbatim: t(
                        "native.assistant.history.emptyDetail",
                        "Conversations with the assistant stay here, so you can come back to them later.")))
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func row(_ item: ThreadListItem) -> some View {
        ThreadListRow(
            item: item, isSelected: item.id == selection,
            rowActions: rowActions(for: item), onSelect: { actions.select(item.id) }
        )
        .popover(isPresented: presence(of: item.id, in: $renaming), arrowEdge: .trailing) {
            ThreadRenamePopover(title: item.title) { title in
                renaming = nil
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, trimmed != item.title { actions.rename(item.id, trimmed) }
            } onCancel: {
                renaming = nil
            }
        }
        .popover(isPresented: presence(of: item.id, in: $deleting), arrowEdge: .trailing) {
            ThreadDeletePopover(title: item.title) {
                deleting = nil
                actions.delete(item.id)
            }
        }
    }

    private func rowActions(for item: ThreadListItem) -> [RowAction] {
        [
            RowAction(
                title: item.isPinned
                    ? t("native.assistant.history.unpin", "Unpin") : t("native.assistant.history.pin", "Pin"),
                symbol: item.isPinned ? "pin.slash" : "pin"
            ) { actions.setPinned(item.id, !item.isPinned) },
            RowAction(title: t("native.assistant.history.rename", "Rename…"), symbol: "pencil") {
                renaming = item.id
            },
            RowAction(
                title: t("native.assistant.history.delete", "Delete…"), symbol: "trash", isDestructive: true,
                startsGroup: true
            ) { deleting = item.id },
        ]
    }

    private func presence(of id: UUID, in state: Binding<UUID?>) -> Binding<Bool> {
        Binding(
            get: { state.wrappedValue == id },
            set: { if !$0, state.wrappedValue == id { state.wrappedValue = nil } })
    }
}

/// A day's header over its rows.
private struct ThreadListHeader: View {
    let title: String
    let isFirst: Bool

    var body: some View {
        Text(verbatim: title)
            .font(.system(.callout, weight: .semibold))
            .foregroundStyle(Chrome.secondaryText)
            .padding(.horizontal, Chrome.rowHorizontalPadding)
            .padding(.top, isFirst ? 2 : 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One conversation on one line: its badge, title, and the time or its actions.
private struct ThreadListRow: View {
    let item: ThreadListItem
    let isSelected: Bool
    let rowActions: [RowAction]
    let onSelect: () -> Void

    @State private var isHovering = false
    @State private var isMenuPresented = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Chrome.rowCornerRadius, style: .continuous)
        let showsActions = isHovering || isMenuPresented
        Button(action: onSelect) {
            HStack(spacing: 8) {
                ThreadListBadge(item: item)
                    .frame(width: Chrome.iconSize)
                Text(verbatim: item.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(Chrome.primaryText.opacity(isSelected ? 1 : 0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
            }
            .padding(.leading, Chrome.rowHorizontalPadding)
            .padding(.trailing, Chrome.rowHorizontalPadding + 44)
            .frame(minHeight: Chrome.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape
                    .fill(Chrome.overlay(isSelected ? 0.12 : isHovering ? 0.06 : 0))
                    .animation(Chrome.hover, value: isSelected)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            Group {
                if showsActions {
                    RowActionsButton(actions: rowActions, isPresented: $isMenuPresented)
                } else {
                    ThreadListStatus(item: item)
                }
            }
            .padding(.trailing, 6)
        }
        .onHover { hovering in
            withAnimation(Chrome.hover) { isHovering = hovering }
        }
        .contextMenu { [rowActions] in
            RowActionMenuButtons(actions: rowActions)
        }
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The mark in front of a row: a raised hand while it waits for approval, the spinner
/// while it works, the pin, or the CLI it talks to.
private struct ThreadListBadge: View {
    let item: ThreadListItem

    var body: some View {
        SidebarIconBadge {
            switch item.activity {
            case .awaitingApproval:
                SidebarSymbol("hand.raised.fill")
                    .foregroundStyle(Chrome.orange)
            case .working:
                MiniSpinner(cellSize: 2.4)
            case .idle:
                if item.isPinned {
                    SidebarSymbol("pin.fill", scale: 0.9)
                        .foregroundStyle(Chrome.danger.opacity(0.85))
                } else {
                    ProviderIcon(provider: item.provider, size: 14)
                }
            }
        }
    }
}

/// The row's trailing word: "Waiting for approval", "Working" or how long ago.
private struct ThreadListStatus: View {
    let item: ThreadListItem

    var body: some View {
        switch item.activity {
        case .awaitingApproval:
            Text(verbatim: t("native.assistant.history.awaitingApproval", "Approval"))
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Chrome.orange)
                .padding(.trailing, 4)
        case .working:
            Text(verbatim: t("native.assistant.history.working", "Working"))
                .font(.system(.subheadline))
                .foregroundStyle(Chrome.secondaryText)
                .padding(.trailing, 4)
        case .idle:
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(verbatim: RelativeTime.short(item.updatedAt, now: context.date))
                    .font(.system(.subheadline).monospacedDigit())
                    .foregroundStyle(Chrome.secondaryText.opacity(0.8))
                    .padding(.trailing, 4)
            }
        }
    }
}

/// Asks before a conversation is deleted, on the row itself.
private struct ThreadDeletePopover: View {
    let title: String
    let onDelete: () -> Void

    var body: some View {
        PopoverMenu {
            PopoverSectionHeader(t("native.assistant.history.deleteTitle", "Delete this conversation?"))
            PopoverNote(
                t(
                    "native.assistant.history.deleteNote",
                    "“{title}” and its messages will be removed. The server's files stay as they are.",
                    ["title": title]))
            PopoverDivider()
            PopoverItem(
                t("native.assistant.history.deleteConfirm", "Delete conversation"), symbol: "trash",
                isDestructive: true, action: onDelete)
        }
        .frame(width: 280)
    }
}

/// The title field and the choice, on the row itself. Clicking away keeps the title.
private struct ThreadRenamePopover: View {
    let onRename: (String) -> Void
    let onCancel: () -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(title: String, onRename: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.onRename = onRename
        self.onCancel = onCancel
        _text = State(initialValue: title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: t("native.assistant.history.renameTitle", "Rename conversation"))
                .font(.system(.body, weight: .semibold))
            TextField(text: $text) { Text(verbatim: t("native.assistant.history.titleField", "Title")) }
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit { onRename(text) }
            HStack {
                Spacer()
                Button(t("native.assistant.history.cancel", "Cancel"), action: onCancel)
                    .buttonStyle(.bordered)
                Button(t("native.assistant.history.renameConfirm", "Rename")) { onRename(text) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.regular)
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { isFocused = true }
    }
}
