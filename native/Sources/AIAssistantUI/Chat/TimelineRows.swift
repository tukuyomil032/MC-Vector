import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localize chat actions, work labels, and statuses; retain message and tool rows; remove Hydra, Git change review, and revert UI. Not the original Droppy Code.
import AppKit
import SwiftUI

/// The timeline's shared geometry. One vertical rhythm governs every pair of rows —
/// reply to reply, reply to work line, work line to row — so the distance between
/// text and the steps never varies. A message's hover controls sit inside that gap
/// rather than widening it.
@available(macOS 26, *)
enum TimelineMetrics {
    /// The gap between any two consecutive rows in the timeline.
    static let rowSpacing: CGFloat = 20
    /// The room a message keeps for its hover line (copy, edit). Reserved inside
    /// the row so showing the controls never moves text, then subtracted from the
    /// row's own height so they fill the gap below instead of adding to it.
    static let hoverLineHeight: CGFloat = 22
    /// The icon column every transcript row starts with. Rows carry no leading inset,
    /// so the column sits on the reply text's own x and all labels line up after it.
    static let iconWidth: CGFloat = 16
    static let iconSpacing: CGFloat = 8
    /// One pill for everything that sits in the conversation as a badge or a card: the
    /// question badge, a notice, and the working line. Same corner, same insets, so they line up in the column
    /// and read as one family. Trailing is wider than leading because most end in a
    /// chevron or a time, which sits lighter than the glyph that opens them.
    static let pillLeading: CGFloat = 12
    static let pillTrailing: CGFloat = 14
    static let pillVertical: CGFloat = 8
    static let pillRadius: CGFloat = 18
}

/// The pasteboard half of `CopyButton` (see MarkdownView.swift), for the message menus.
@available(macOS 26, *)
private func copyMessageText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(ProseReflow.reflowed(text), forType: .string)
}

/// The last whole fenced code block's code, if the text holds one: a simple scan for
/// lines starting with three backticks.
@available(macOS 26, *)
private func lastCodeBlock(in text: String) -> String? {
    var last: String?
    var open: [String]?
    for line in text.components(separatedBy: "\n") {
        if line.hasPrefix("```") {
            if let done = open {
                last = done.joined(separator: "\n")
                open = nil
            } else {
                open = []
            }
        } else {
            open?.append(line)
        }
    }
    return last
}

@available(macOS 26, *)
struct UserMessageRow: View {
    let entry: TimelineEntry
    let runtime: ThreadRuntime

    @State private var isHovering = false
    /// The editor popover, anchored to the pencil.
    @State private var editor = PromptEditorPopover<MessageEditor>()

    var body: some View {
        if case .user(let message) = entry.item.content {
            // Which message is open for editing is the thread's, so the editor survives
            // the row: leaving the thread closes the popover only, and the row coming
            // back reopens it on the edit as it was left.
            let isEditing = entry.turnID != nil && runtime.messageEdit?.id == entry.turnID
            VStack(alignment: .trailing, spacing: 6) {
                if !message.attachments.isEmpty {
                    AttachmentStrip(attachments: message.attachments)
                }
                let parts = ReplyQuote.peel(message.text)
                if !parts.quotes.isEmpty {
                    // The quotes the message led with, as the chips the chat box showed them in,
                    // so a reply reads as a reply and the bubble keeps only the typed words.
                    VStack(alignment: .trailing, spacing: 4) {
                        ForEach(parts.quotes) { quote in
                            HStack(spacing: 5) {
                                Image(systemName: "text.quote")
                                    .font(.system(.footnote, weight: .semibold))
                                    .foregroundStyle(Chrome.secondaryText)
                                Text(verbatim: quote.excerpt)
                                    .font(.system(.subheadline))
                                    .foregroundStyle(Chrome.primaryText.opacity(0.9))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: 260, alignment: .leading)
                            }
                            .fixedSize()
                            .modifier(ChipChrome())
                            .help(quote.text)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(
                                Text(
                                    verbatim: t(
                                        "native.assistant.chat.quoteAccessibility", "Quote: {excerpt}",
                                        ["excerpt": quote.excerpt])))
                        }
                    }
                    .padding(.trailing, UserBubble.tail)
                }
                if !parts.body.isEmpty {
                    // The user's own words render like the answers do: a domain types as a link
                    // with its favicon in front. `hugsContent` keeps the bubble hugging its text
                    // instead of filling the row.
                    InlineText(parts.body, hugsContent: true)
                        .textSelection(.enabled)
                        .padding(.leading, 14)
                        // The tail hangs past the body; the text keeps its inset from the body.
                        .padding(.trailing, 14 + UserBubble.tail)
                        .padding(.vertical, 9)
                        .background(.tint.opacity(0.14), in: UserBubble())
                }
                HStack(spacing: 2) {
                    if let turnID = entry.turnID {
                        Button {
                            // The pencil toggles: a second tap while open closes the editor.
                            runtime.messageEdit =
                                isEditing
                                ? nil : PromptEdit(id: turnID, text: message.text, attachments: message.attachments)
                        } label: {
                            Image(systemName: "pencil")
                                .frame(width: 22, height: 22)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(isEditing ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .help(Text(verbatim: t("native.assistant.chat.editMessage", "Edit message")))
                        .background {
                            AttachmentAnchorCapture { anchor in
                                editor.setAnchor(anchor)
                                // The anchor lands in its window after the row appears: the
                                // moment a reopened thread can show the editor again.
                                syncEditor(isEditing)
                            }
                        }
                    }
                }
                // Pinned to the hover line's room, so the row keeps it (and the gap
                // math below holds) with no copy button left to size it.
                .frame(height: TimelineMetrics.hoverLineHeight)
                .opacity(isHovering || isEditing ? 1 : 0)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 96)
            // The binding alone, so the hover responder never keeps this row (and its
            // message) alive after it scrolls away.
            .onHover { [hovering = $isHovering] in hovering.wrappedValue = $0 }
            .rightClickPopover { [message] in Self.messageActions(text: message.text) }
            // The room for the hover line lives inside the row but is taken back out
            // of its height, so the controls show up in the gap to the next row and
            // that gap stays the same whether or not they are showing. (6 = the
            // VStack's spacing above them.)
            .padding(.bottom, -(TimelineMetrics.hoverLineHeight + 6))
            .onChange(of: isEditing) { _, editing in syncEditor(editing) }
            .onDisappear { editor.close() }
        }
    }

    private func syncEditor(_ isEditing: Bool) {
        editor.sync(
            isEditing ? runtime.messageEdit : nil, dismiss: { runtime.messageEdit = nil },
            content: { edit in MessageEditor(edit: edit, runtime: runtime) })
    }

    /// The context menu's items, from value snapshots with weak captures: the AppKit menu
    /// outlives the right-click, so its callbacks must not retain the row.
    private static func messageActions(text: String) -> [RowAction] {
        let textSnapshot = text
        var items = [
            RowAction(
                title: t("native.assistant.chat.copyMessage", "Copy message"), symbol: "doc.on.doc",
                confirms: t("native.assistant.chat.copied", "Copied")
            ) { copyMessageText(MessageText.plain(textSnapshot)) },
            RowAction(
                title: t("native.assistant.chat.copyAsMarkdown", "Copy as markdown"), symbol: "number",
                confirms: t("native.assistant.chat.copied", "Copied")
            ) { copyMessageText(textSnapshot) },
        ]
        return items
    }
}

@available(macOS 26, *)
struct BackgroundTasksWorkingRow: View {
    let descriptions: [String]

    var body: some View {
        HStack(spacing: 8) {
            MiniSpinner(cellSize: 2.4)
            Text(
                verbatim: descriptions.count > 1
                    ? t(
                        "native.assistant.chat.backgroundTasks.other",
                        "Waiting on background tasks: {description} and {count} more",
                        [
                            "description": descriptions.first
                                ?? t("native.assistant.chat.backgroundCommandFallback", "a background command"),
                            "count": String(descriptions.count - 1),
                        ])
                    : t(
                        "native.assistant.chat.backgroundTasks.one", "Waiting on a background task: {description}",
                        [
                            "description": descriptions.first
                                ?? t("native.assistant.chat.backgroundCommandFallback", "a background command")
                        ])
            )
            .font(.chat(.callout))
            .foregroundStyle(Chrome.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(macOS 26, *)
struct UserBubble: Shape {
    static let cornerRadius: CGFloat = 18
    static let tail: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        let r = Self.cornerRadius
        let left = rect.minX
        let top = rect.minY
        let bottom = rect.maxY
        // The body's trailing edge; the tail reaches past it.
        let edge = rect.maxX - Self.tail
        var path = Path()
        path.move(to: CGPoint(x: left + r, y: top))
        path.addLine(to: CGPoint(x: edge - r, y: top))
        path.addArc(
            center: CGPoint(x: edge - r, y: top + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0),
            clockwise: false)
        path.addLine(to: CGPoint(x: edge, y: bottom - 11))
        // Out to the tip at the bottom corner, then curling back in under the body and
        // easing into the bottom edge.
        path.addCurve(
            to: CGPoint(x: edge + Self.tail, y: bottom),
            control1: CGPoint(x: edge, y: bottom - 1),
            control2: CGPoint(x: edge + Self.tail, y: bottom)
        )
        path.addCurve(
            to: CGPoint(x: edge - 7, y: bottom - 4),
            control1: CGPoint(x: edge, y: bottom + 0.5),
            control2: CGPoint(x: edge - 4, y: bottom - 1)
        )
        path.addCurve(
            to: CGPoint(x: edge - 21, y: bottom),
            control1: CGPoint(x: edge - 12, y: bottom),
            control2: CGPoint(x: edge - 16, y: bottom)
        )
        path.addLine(to: CGPoint(x: left + r, y: bottom))
        path.addArc(
            center: CGPoint(x: left + r, y: bottom - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180),
            clockwise: false)
        path.addLine(to: CGPoint(x: left, y: top + r))
        path.addArc(
            center: CGPoint(x: left + r, y: top + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270),
            clockwise: false)
        path.closeSubpath()
        return path
    }
}

@available(macOS 26, *)
struct AttachmentStrip: View {
    let attachments: [Attachment]

    /// One preview panel for the strip, so every photo opens in a single tap no matter
    /// how many are attached, and made on the first tap rather than with the row.
    @State private var preview = AttachmentPreviewSlot()

    var body: some View {
        // Weak/box captures only: hover responders and anchor views must not keep this
        // strip (and its panel) alive after it scrolls away.
        let slot = preview
        // A plain stack hugs the thumbnails, so a trailing-aligned row keeps the
        // photos over the bubble — and the anchor view fills just the photos.
        HStack(spacing: 6) {
            ForEach(attachments) { attachment in
                AttachmentThumbnail(attachment: attachment, preview: preview)
                    .help(attachment.name)
            }
        }
        .background {
            AttachmentAnchorCapture { [weak slot] in slot?.setAnchor($0) }
        }
        .onDisappear { [weak slot] in slot?.close() }
    }
}

@available(macOS 26, *)
struct AttachmentThumbnail: View {
    let attachment: Attachment
    var size: CGFloat = 56
    /// The panel the photo opens in: either a slot, which makes its panel on the first
    /// tap, or one the caller already holds. A strip that scrolls with the conversation
    /// wants the slot; the composer's own strips, which are made once, take either.
    private let slot: AttachmentPreviewSlot?
    private let panel: AttachmentPreviewCoordinator?

    @State private var image: CGImage?
    /// The thumbnail's own NSView, handed to the panel on tap so the arrow
    /// lands on the tapped photo rather than the strip's middle. Mounted once the
    /// pointer has been on the photo: a tap always follows a hover, and a strip
    /// scrolling past should not be building views for a tap that never comes.
    @State private var ownAnchor = WeakView()
    @State private var needsAnchor = false
    /// Never mounts an anchor view of its own: for a strip that keeps every AppKit view
    /// out of SwiftUI's key-view-loop walk (see `WindowRectAnchor`). The panel then aims
    /// at the tap inside the strip's own anchor, which is where the pointer is anyway.
    private let anchorless: Bool

    init(attachment: Attachment, size: CGFloat = 56, preview: AttachmentPreviewSlot, anchorless: Bool = false) {
        self.init(attachment: attachment, size: size, slot: preview, panel: nil, anchorless: anchorless)
    }

    init(attachment: Attachment, size: CGFloat = 56, preview: AttachmentPreviewCoordinator) {
        self.init(attachment: attachment, size: size, slot: nil, panel: preview, anchorless: false)
    }

    private init(
        attachment: Attachment, size: CGFloat, slot: AttachmentPreviewSlot?, panel: AttachmentPreviewCoordinator?,
        anchorless: Bool
    ) {
        self.attachment = attachment
        self.size = size
        self.slot = slot
        self.panel = panel
        self.anchorless = anchorless
        // A photo shown before starts out drawn, so scrolling back to it never fades it in again.
        _image = State(
            initialValue: attachment.isImage ? ThumbnailMemory.image(for: attachment.path, pointSize: size) : nil)
    }

    /// Opens (or closes) the panel for this photo, making one only now if the caller
    /// handed over a slot.
    private func togglePanel() {
        if let slot {
            slot.panel.toggle(attachment, over: ownAnchor.value)
        } else {
            panel?.toggle(attachment, over: ownAnchor.value)
        }
    }

    var body: some View {
        // The anchor box alone: the hover responder and the anchor view must not keep
        // this row (and its attachment) alive after it scrolls away.
        let anchorBox = ownAnchor
        Button {
            togglePanel()
        } label: {
            if attachment.isImage {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.quaternary.opacity(0.6))
                    if let image {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .transition(.opacity)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
            } else if attachment.isVideo {
                AttachmentVideoThumbnail(attachment: attachment, size: size)
            } else {
                // A file fills its chip the way a photo does: the Finder icon at the
                // chip's full size on the same plate, so a text file, a PDF and a
                // folder all read at a glance. The name is the tooltip and the preview
                // panel; at 48pt it never fit under a 16pt icon anyway.
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.quaternary.opacity(0.6))
                    Image(nsImage: FileIcons.icon(for: attachment.path))
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(size * 0.08)
                }
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(Text(verbatim: attachment.name))
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        // The .fill image is drawn wider than the cell before it is clipped;
        // pinning the hit shape to the cell keeps the neighbour's remove badge
        // reachable no matter how hit-testing treats the overflow.
        .contentShape(.rect(cornerRadius: 12, style: .continuous))
        .onHover { [needed = $needsAnchor, anchorless] hovering in
            if hovering, !anchorless, !needed.wrappedValue { needed.wrappedValue = true }
        }
        .background {
            if needsAnchor, !anchorless {
                AttachmentAnchorCapture { [weak anchorBox] in anchorBox?.value = $0 }
            }
        }
        .task(id: attachment.path) {
            guard attachment.isImage else { return }
            if let known = ThumbnailMemory.image(for: attachment.path, pointSize: size) {
                if image !== known { image = known }
                return
            }
            guard
                let thumbnail = await ThumbnailCache.shared.thumbnail(
                    for: attachment.path, pointSize: size, fillingSquare: true)
            else { return }
            ThumbnailMemory.store(thumbnail.image, for: attachment.path, pointSize: size)
            withAnimation(.easeOut(duration: 0.15)) { image = thumbnail.image }
        }
    }
}

@available(macOS 26, *)
struct AssistantMessageRow: View {
    let entry: TimelineEntry
    /// The turn's summary, set only on the turn's last reply. Precomputed by the
    /// timeline, so rows never scan the thread.
    let summary: TurnSummary?
    let runtime: ThreadRuntime
    @State private var isHovering = false

    var body: some View {
        if case .assistant(let message) = entry.item.content {
            VStack(alignment: .leading, spacing: 2) {
                MarkdownView(text: message.text, isStreaming: message.isStreaming).equatable()
                // One side for both kinds of message: the summary sits on the trailing
                // edge, where the copy control used to be.
                HStack(spacing: 8) {
                    if let summary {
                        Text(TurnEndRow.label(for: summary))
                            .font(.chat(.caption))
                            .foregroundStyle(Chrome.secondaryText)
                    }
                    Spacer(minLength: 8)
                }
                // Pinned to the hover line's room, so the row keeps it (and the gap math
                // below holds) with no copy button left to size it.
                .frame(height: TimelineMetrics.hoverLineHeight)
                .opacity(isHovering && !message.isStreaming ? 1 : 0)
            }
            .onHover { [hovering = $isHovering] isOver in
                withAnimation(.easeOut(duration: 0.12)) { hovering.wrappedValue = isOver }
            }
            .messageMenu(text: message.text, runtime: runtime)
            // Same trade as the user row: the hover line's room stays inside the row
            // (so hovering it works and text never moves), but not in its height, so
            // the controls fill the gap below instead of adding to it. (2 = the
            // VStack's spacing above them.)
            .padding(.bottom, -(TimelineMetrics.hoverLineHeight + 2))
        }
    }

    /// The context menu's items, from value snapshots with weak captures: the AppKit menu
    /// outlives the right-click, so its callbacks must not retain the row.
    static func messageActions(text: String, code: String?, runtime: ThreadRuntime) -> [RowAction] {
        let textSnapshot = text
        let codeSnapshot = code
        var items = [
            RowAction(
                title: t("native.assistant.chat.copyMessage", "Copy message"), symbol: "doc.on.doc",
                confirms: t("native.assistant.chat.copied", "Copied")
            ) { copyMessageText(MessageText.plain(textSnapshot)) },
            RowAction(
                title: t("native.assistant.chat.copyAsMarkdown", "Copy as markdown"), symbol: "number",
                confirms: t("native.assistant.chat.copied", "Copied")
            ) { copyMessageText(textSnapshot) },
        ]
        if let codeSnapshot {
            items.append(
                RowAction(
                    title: t("native.assistant.chat.copyLastCodeBlock", "Copy last code block"),
                    symbol: "chevron.left.forwardslash.chevron.right",
                    confirms: t("native.assistant.chat.copied", "Copied")
                ) { [code = codeSnapshot] in
                    copyMessageText(code)
                })
        }
        items.append(
            RowAction(
                title: t("native.assistant.chat.addToReply", "Add to reply"), symbol: "arrow.turn.down.left",
                startsGroup: true, confirms: t("native.assistant.chat.added", "Added")
            ) { [weak runtime] in
                guard let runtime else { return }
                guard !runtime.draft.quotes.contains(where: { $0.text == textSnapshot }) else { return }
                runtime.draft.quotes.append(ReplyQuote(text: textSnapshot))
            })
        return items
    }
}

@available(macOS 26, *)
extension View {
    /// The right-click popover of a reply, opened at the pointer, wherever its text
    /// is shown: copy, the last code block, quoting it into the chat box.
    /// Snapshots only: the popover builder must not capture the
    /// row, so the popover cannot pin the row's state storage after dismiss.
    func messageMenu(text: String, runtime: ThreadRuntime) -> some View {
        rightClickPopover { [text, runtime] in
            AssistantMessageRow.messageActions(
                text: text,
                code: lastCodeBlock(in: text),
                runtime: runtime
            )
        }
    }
}

@available(macOS 26, *)
private struct FoldedAnswerView: View {
    let text: String
    let runtime: ThreadRuntime

    var body: some View {
        MarkdownView(text: text).equatable()
            .messageMenu(text: text, runtime: runtime)
    }
}

/// Consecutive tool calls, rendered inline with no card: a summary header
/// ("Edited files, ran commands") whose chevron collapses the rows. A group the
/// agent has moved on from (reply text follows it) starts collapsed, so past work
/// reads as one tappable line above the answer; the live group stays expanded.
/// A lone tool renders as its row alone.
@available(macOS 26, *)
struct WorkGroup: View {
    let entries: [TimelineEntry]
    var workingDirectory: String?
    var startsCollapsed = false
    @State private var isCollapsed: Bool
    @State private var showsAll = false
    @Environment(\.revealTimelineEnd) private var revealBox

    init(entries: [TimelineEntry], workingDirectory: String? = nil, startsCollapsed: Bool = false) {
        self.entries = entries
        self.workingDirectory = workingDirectory
        self.startsCollapsed = startsCollapsed
        _isCollapsed = State(initialValue: startsCollapsed)
    }

    var body: some View {
        if entries.count == 1, let only = entries.first {
            ToolRow(entry: only, workingDirectory: workingDirectory)
        } else {
            VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
                Button {
                    if isCollapsed {
                        withAnimation(.snappy(duration: 0.24)) {
                            isCollapsed = false
                        }
                        revealBox?.action()
                    } else {
                        withAnimation(.snappy(duration: 0.24)) {
                            isCollapsed = true
                        }
                    }
                } label: {
                    HStack(spacing: TimelineMetrics.iconSpacing) {
                        Image(systemName: WorkGroupSummary.symbol(for: entries))
                            .font(.chat(.caption))
                            .foregroundStyle(Chrome.secondaryText)
                            .frame(width: TimelineMetrics.iconWidth)
                        Text(verbatim: WorkGroupSummary.text(for: entries))
                            .foregroundStyle(Chrome.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.chat(.caption2, weight: .semibold))
                            .foregroundStyle(Chrome.secondaryText)
                            .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    }
                    .font(.chat(.callout))
                    .padding(.trailing, 12)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(
                    Text(
                        verbatim: isCollapsed
                            ? t("native.assistant.chat.showTheseSteps", "Show these steps")
                            : t("native.assistant.chat.hideTheseSteps", "Hide these steps"))
                )
                .accessibilityLabel(
                    Text(
                        verbatim: isCollapsed
                            ? t("native.assistant.chat.showTheseSteps", "Show these steps")
                            : t("native.assistant.chat.hideTheseSteps", "Hide these steps")))
                if !isCollapsed {
                    WorkSteps(entries: entries, workingDirectory: workingDirectory, showsAll: $showsAll)
                }
            }
            .onChange(of: startsCollapsed) { _, collapsed in
                // One-way: arriving reply text collapses the group, but a group
                // the reader opened never snaps shut on its own.
                if collapsed { isCollapsed = true }
            }
        }
    }
}

/// A tool group's rows: only the two latest steps show, the rest fold under
/// one "N earlier steps" line until tapped. Shared by the expanded work group
/// and the running turn's working line.
@available(macOS 26, *)
struct WorkSteps: View {
    let entries: [TimelineEntry]
    var workingDirectory: String?
    @Binding var showsAll: Bool
    @Environment(\.revealTimelineEnd) private var revealBox

    var body: some View {
        let hidden = showsAll ? 0 : max(0, entries.count - 2)
        if hidden > 0 {
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    showsAll = true
                    revealBox?.action()
                }
            } label: {
                HStack(spacing: TimelineMetrics.iconSpacing) {
                    Image(systemName: "ellipsis")
                        .font(.chat(.caption))
                        .foregroundStyle(Chrome.secondaryText)
                        .frame(width: TimelineMetrics.iconWidth)
                    Text(
                        verbatim: hidden == 1
                            ? t("native.assistant.chat.earlierStepCount.one", "1 earlier step")
                            : t(
                                "native.assistant.chat.earlierStepCount.other", "{count} earlier steps",
                                ["count": String(hidden)])
                    )
                    .foregroundStyle(Chrome.secondaryText)
                }
                .font(.chat(.callout))
                .padding(.trailing, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        ForEach(entries.suffix(entries.count - hidden)) { entry in
            if case .assistant(let message) = entry.item.content {
                // What the agent said between two steps, read as a step of the work: small
                // and dimmed like its thinking, in line with the tool rows.
                MarkdownView(text: message.text, isStreaming: message.isStreaming).equatable()
                    .foregroundStyle(Chrome.secondaryText)
                    .environment(\.markdownPointSize, 12)
                    .environment(\.markdownDimmed, true)
                    .padding(.leading, TimelineMetrics.iconWidth + TimelineMetrics.iconSpacing)
            } else {
                ToolRow(entry: entry, workingDirectory: workingDirectory)
            }
        }
    }
}

/// The "Edited files, ran commands" line above a tool group, derived from the
/// calls' kinds rather than their localized titles. First part capitalized, the
/// rest lowered, in a fixed kind order. A kind with a call still running reads
/// in the present tense ("Editing files, ran commands").
///
/// Main-actor isolated like the entries it reads: `TimelineEntry.item` lives on
/// the main actor, so this can only run where view bodies run.
@available(macOS 26, *)
@MainActor
enum WorkGroupSummary {
    private static let order: [ToolCall.Kind] = [.edit, .read, .command, .search, .web, .mcp, .other]

    static func text(for entries: [TimelineEntry]) -> String {
        // Kind → whether a call of it is still running, in one pass; this runs once a
        // second under the working indicator.
        var running: [ToolCall.Kind: Bool] = [:]
        for entry in entries {
            guard case .tool(let call) = entry.item.content else { continue }
            running[call.kind, default: false] = running[call.kind, default: false] || call.status == .running
        }
        var parts: [String] = []
        for kind in order {
            guard let isRunning = running[kind] else { continue }
            parts.append(label(for: kind, running: isRunning))
        }
        if parts.isEmpty { return t("native.assistant.chat.worked", "Worked") }
        guard parts.count > 1 else { return parts[0] }
        let rest = parts.dropFirst().map { part -> String in
            guard let head = part.first else { return part }
            return String(head).lowercased() + String(part.dropFirst())
        }
        return ([parts[0]] + rest).joined(separator: ", ")
    }

    static func symbol(for entries: [TimelineEntry]) -> String {
        let kinds = Set(
            entries.compactMap { entry -> ToolCall.Kind? in
                guard case .tool(let call) = entry.item.content else { return nil }
                return call.kind
            })
        let order: [ToolCall.Kind] = [.edit, .read, .command, .search, .web, .mcp, .other]
        guard let first = order.first(where: { kinds.contains($0) }) else { return "wrench.and.screwdriver" }
        return ToolPresentation.symbol(for: first)
    }

    private static func label(for kind: ToolCall.Kind, running: Bool) -> String {
        switch kind {
        case .edit:
            running
                ? t("native.assistant.chat.work.edit.running", "Editing files")
                : t("native.assistant.chat.work.edit.done", "Edited files")
        case .read:
            running
                ? t("native.assistant.chat.work.read.running", "Reading files")
                : t("native.assistant.chat.work.read.done", "Read files")
        case .command:
            running
                ? t("native.assistant.chat.work.command.running", "Running commands")
                : t("native.assistant.chat.work.command.done", "Ran commands")
        case .search:
            running
                ? t("native.assistant.chat.work.search.running", "Searching")
                : t("native.assistant.chat.work.search.done", "Searched")
        case .web:
            running
                ? t("native.assistant.chat.work.web.running", "Browsing")
                : t("native.assistant.chat.work.web.done", "Browsed")
        case .mcp:
            running
                ? t("native.assistant.chat.work.mcp.running", "Calling tools")
                : t("native.assistant.chat.work.mcp.done", "Called tools")
        case .agent:
            running
                ? t("native.assistant.chat.work.agent.running", "Using tools")
                : t("native.assistant.chat.work.agent.done", "Used tools")
        case .other:
            running
                ? t("native.assistant.chat.work.other.running", "Using tools")
                : t("native.assistant.chat.work.other.done", "Used tools")
        }
    }
}

@available(macOS 26, *)
struct ToolRow: View {
    let entry: TimelineEntry
    var workingDirectory: String?
    @State private var isExpanded = false
    /// The row's label, so an image preview opens against the text that was tapped.
    /// Created on first hover because most tool rows never open a preview.
    @State private var preview = AttachmentPreviewSlot()
    /// Whether the pointer has been on the row's label, which is when its anchor view is
    /// mounted. A click always follows a hover, and hovering is off while the timeline
    /// scrolls, so a row scrolling past never mounts one. Once mounted it stays: a popover
    /// is positioned against this view, and taking it away under an open one closes it.
    @State private var needsAnchor = false
    @Environment(\.revealTimelineEnd) private var revealBox

    var body: some View {
        if case .tool(let call) = entry.item.content {
            let imagePath = PreviewImages.resolveToolImagePath(for: call, workingDirectory: workingDirectory)
            let showsOutput = !call.output.isEmpty || !(call.detail ?? "").isEmpty
            let opensImage = imagePath != nil && (call.kind == .read || !showsOutput)
            let isTappable = opensImage || showsOutput
            let slot = preview
            VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
                if isTappable {
                    Button {
                        [weak slot, revealBox, expanded = $isExpanded] in
                        if opensImage, let imagePath {
                            slot?.panel.toggle(
                                PreviewImages.attachment(for: imagePath), over: slot?.anchor.value, edge: .minY)
                        } else {
                            withAnimation(.snappy(duration: 0.24)) {
                                expanded.wrappedValue.toggle()
                                if expanded.wrappedValue { revealBox?.action() }
                            }
                        }
                    } label: {
                        line(call: call, imagePath: imagePath, opensImage: opensImage, showsOutput: showsOutput)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(Text(verbatim: helpText(opensImage: opensImage, showsOutput: showsOutput)))
                } else {
                    line(call: call, imagePath: imagePath, opensImage: opensImage, showsOutput: showsOutput)
                }
                if isExpanded, showsOutput, !opensImage {
                    ToolDetailView(call: call, workingDirectory: workingDirectory)
                        .padding(.trailing, 12)
                }
            }
            .onDisappear { [weak slot] in slot?.close() }
        }
    }

    /// The row itself: icon, text, stats and chevron, laid out the same whether or not
    /// the line can be tapped.
    @ViewBuilder
    private func line(call: ToolCall, imagePath: String?, opensImage: Bool, showsOutput: Bool) -> some View {
        // The slot alone: the hover responder and the anchor view must not keep this
        // row's entry (and its text) alive after it scrolls away.
        let previewSlot = preview
        let mcp = ToolPresentation.mcpParts(call)
        let isBadge = mcp != nil
        HStack(spacing: TimelineMetrics.iconSpacing) {
            HStack(spacing: isBadge ? 8 : TimelineMetrics.iconSpacing) {
                if let mcp {
                    MCPGlyph(server: mcp.server, size: 18, isRunning: call.status == .running, status: call.status)
                } else {
                    ToolStatusIcon(call: call, symbol: imagePath != nil && call.kind == .read ? "photo" : nil)
                }
                // One text run after the icon, so the row reads as
                // icon + space + text instead of three spaced items.
                Text(
                    verbatim: mcp.map { ToolPresentation.mcpLabel(server: $0.server, tool: $0.tool) }
                        ?? ToolPresentation.label(for: call)
                )
                .font(isBadge ? .chat(.callout, weight: .medium) : .chat(.callout))
                .foregroundStyle(isBadge ? AnyShapeStyle(Chrome.primaryText.opacity(0.9)) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .truncationMode(.middle)
                if opensImage {
                    Image(systemName: "chevron.down")
                        .font(.chat(.caption2, weight: .semibold))
                        .foregroundStyle(Chrome.secondaryText)
                } else if showsOutput {
                    Image(systemName: "chevron.right")
                        .font(.chat(.caption2, weight: .semibold))
                        .foregroundStyle(Chrome.secondaryText)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
            }
            .padding(.leading, isBadge ? TimelineMetrics.pillLeading : 0)
            .padding(.trailing, isBadge ? TimelineMetrics.pillTrailing : 0)
            .padding(.vertical, isBadge ? TimelineMetrics.pillVertical : 0)
            .background {
                if isBadge {
                    RoundedRectangle(cornerRadius: TimelineMetrics.pillRadius, style: .continuous)
                        .fill(.quaternary.opacity(0.32))
                }
            }
            .onHover { [needed = $needsAnchor] hovering in
                if hovering, !needed.wrappedValue { needed.wrappedValue = true }
            }
            .background {
                if opensImage, needsAnchor {
                    AttachmentAnchorCapture { [weak previewSlot] in previewSlot?.setAnchor($0) }
                }
            }
            Spacer(minLength: 8)
            if call.status == .failed, let exitCode = call.exitCode {
                Text(verbatim: t("native.assistant.chat.exitCode", "exit {code}", ["code": String(exitCode)]))
                    .font(.chat(.caption).monospacedDigit())
                    .foregroundStyle(Chrome.danger)
            } else if call.status == .declined {
                Text(verbatim: t("native.assistant.chat.declined", "Declined"))
                    .font(.chat(.caption))
                    .foregroundStyle(Chrome.warning)
            }
        }
        .font(.chat(.callout))
        .padding(.trailing, 12)
    }

    private func helpText(opensImage: Bool, showsOutput: Bool) -> String {
        if opensImage { return t("native.assistant.chat.showImage", "Show the image") }
        guard showsOutput else { return "" }
        return isExpanded
            ? t("native.assistant.chat.hideOutput", "Hide the output")
            : t("native.assistant.chat.showOutput", "Show the output")
    }
}

@available(macOS 26, *)
private struct ToolStatusIcon: View {
    let call: ToolCall
    /// Stands in for the kind's symbol: a photo for a read that looked at one.
    var symbol: String?

    var body: some View {
        Group {
            switch call.status {
            case .running:
                ProgressView()
                    .controlSize(.mini)
            case .failed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Chrome.danger)
            case .declined:
                Image(systemName: "hand.raised.slash")
                    .foregroundStyle(Chrome.warning)
            case .completed:
                Image(systemName: symbol ?? ToolPresentation.symbol(for: call.kind))
                    .foregroundStyle(Chrome.secondaryText)
            }
        }
        .font(.chat(.caption))
        .frame(width: TimelineMetrics.iconWidth)
    }
}

@available(macOS 26, *)
private struct ToolDetailView: View {
    let call: ToolCall
    var workingDirectory: String?

    @State private var showsFullOutput = false

    /// Tool output renders inline and collapsed: a nested scroll view inside the
    /// timeline's scroll view fights gestures and hitches, and materializing tens of
    /// thousands of characters at once is what made expanding feel laggy.
    private static let outputLineLimit = 30

    /// The first `lines` lines of `text`, without splitting the rest.
    private static func head(of text: String, lines: Int) -> String {
        var remaining = lines
        for index in text.utf8.indices where text.utf8[index] == 0x0A {
            remaining -= 1
            if remaining == 0 { return String(text[..<index]) }
        }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
            if let imagePath = PreviewImages.resolveToolImagePath(for: call, workingDirectory: workingDirectory) {
                ToolImagePreview(path: imagePath)
            }
            if let detail = call.detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.chat(.caption, design: .monospaced))
                    .foregroundStyle(Chrome.secondaryText)
                    .textSelection(.enabled)
                    .lineLimit(12)
            }
            if !call.output.isEmpty {
                // A running command's row re-renders on every flush of its output: the
                // preview scans for its thirty-first newline rather than splitting the
                // whole output into lines, as `CodeBlock` does.
                let output = call.output.trimmingCharacters(in: .newlines)
                let lineCount = 1 + output.utf8.count { $0 == 0x0A }
                let collapsed = !showsFullOutput && lineCount > Self.outputLineLimit
                let visible = collapsed ? Self.head(of: output, lines: Self.outputLineLimit) : output
                VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
                    Text(verbatim: visible)
                        .font(.chat(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 10, style: .continuous))
                    if lineCount > Self.outputLineLimit {
                        Button {
                            showsFullOutput.toggle()
                        } label: {
                            Text(
                                verbatim: showsFullOutput
                                    ? t("native.assistant.chat.showLess", "Show less")
                                    : t(
                                        "native.assistant.chat.showFullOutput", "Show full output ({count} lines)",
                                        ["count": String(lineCount)]))
                        }
                        .buttonStyle(.link)
                        .font(.chat(.caption))
                    }
                }
            }
        }
    }
}

@available(macOS 26, *)
@MainActor
enum ToolPresentation {
    /// The row's text run: verb plus subject. Agents that title a call with the
    /// tool's own name ("Edit file", "Write file") would read "Edited Edit file" or
    /// "Editing Write file" — a leading word that only restates the kind goes, so it
    /// reads "Edited file".
    static func label(for call: ToolCall) -> String {
        let roots: [String] =
            switch call.kind {
            case .command: ["run", "bash", "shell", "exec", "execute", "command"]
            case .read: ["read", "view", "open", "cat"]
            case .edit: ["edit", "write", "multiedit", "create", "notebookedit", "apply_patch", "patch"]
            case .search: ["search", "grep", "glob", "find"]
            case .web: ["fetch", "webfetch", "websearch", "browse"]
            case .mcp: ["call"]
            case .agent: ["use", "delegate", "agent", "task"]
            case .other: ["use"]
            }
        var subject = call.title
        let words = call.title.split(separator: " ", maxSplits: 1)
        if let first = words.first?.lowercased(), roots.contains(first) {
            subject = words.count > 1 ? String(words[1]) : ""
        }
        return [verb(for: call), subject].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func verb(for call: ToolCall) -> String {
        let running = call.status == .running
        return switch call.kind {
        case .command:
            running
                ? t("native.assistant.chat.toolVerb.command.running", "Running")
                : t("native.assistant.chat.toolVerb.command.done", "Ran")
        case .read:
            running
                ? t("native.assistant.chat.toolVerb.read.running", "Reading")
                : t("native.assistant.chat.toolVerb.read.done", "Read")
        case .edit:
            running
                ? t("native.assistant.chat.toolVerb.edit.running", "Editing")
                : t("native.assistant.chat.toolVerb.edit.done", "Edited")
        case .search:
            running
                ? t("native.assistant.chat.toolVerb.search.running", "Searching")
                : t("native.assistant.chat.toolVerb.search.done", "Searched")
        case .web:
            running
                ? t("native.assistant.chat.toolVerb.web.running", "Browsing")
                : t("native.assistant.chat.toolVerb.web.done", "Browsed")
        case .mcp:
            running
                ? t("native.assistant.chat.toolVerb.mcp.running", "Calling")
                : t("native.assistant.chat.toolVerb.mcp.done", "Called")
        case .agent:
            running
                ? t("native.assistant.chat.toolVerb.agent.running", "Using")
                : t("native.assistant.chat.toolVerb.agent.done", "Used")
        case .other:
            running
                ? t("native.assistant.chat.toolVerb.other.running", "Using")
                : t("native.assistant.chat.toolVerb.other.done", "Used")
        }
    }

    static func symbol(for kind: ToolCall.Kind) -> String {
        switch kind {
        case .command: "terminal"
        case .read: "doc.text"
        case .edit: "pencil"
        case .search: "magnifyingglass"
        case .web: "globe"
        case .mcp: "puzzlepiece.extension"
        case .agent: "wrench.and.screwdriver"
        case .other: "wrench.and.screwdriver"
        }
    }

    static func mcpParts(_ call: ToolCall) -> (server: String, tool: String)? {
        guard call.kind == .mcp else { return nil }
        guard let range = call.title.range(of: " · ") else { return nil }
        let server = String(call.title[..<range.lowerBound]).trimmed
        let tool = String(call.title[range.upperBound...]).trimmed
        guard !server.isEmpty, !tool.isEmpty else { return nil }
        return (server, tool)
    }

    static func mcpLabel(server: String, tool: String) -> String {
        "\(server): \(tool)"
    }
}

@available(macOS 26, *)
struct PlanCard: View {
    let entry: TimelineEntry
    let runtime: ThreadRuntime

    @State private var isShowingPlan = false

    var body: some View {
        if case .plan(let plan) = entry.item.content {
            ChatBadge(
                title: Self.title(for: plan.state),
                caption: Self.caption(for: plan.state),
                showsChevron: !plan.markdown.isEmpty,
                needsAttention: Self.needsAttention(for: plan.state),
                isEnabled: !plan.markdown.isEmpty,
                isPresented: $isShowingPlan,
                glyph: {
                    if plan.state == .drafting {
                        WorkingSpinner(cellSize: 3).frame(width: 14)
                    } else {
                        Image(systemName: "list.bullet.clipboard").foregroundStyle(.tint)
                    }
                },
                detail: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(verbatim: t("native.assistant.chat.plan", "Plan")).font(.chat(.headline))
                            Spacer()
                            CopyButton(text: plan.markdown)
                        }
                        PopoverScroll(maxHeight: 420) {
                            MarkdownView(text: plan.markdown, isStreaming: plan.state == .drafting).equatable()
                                .padding(.horizontal, 16)
                        }
                        if plan.state == .proposed {
                            // The controls stay where they are while the thread is busy, greyed
                            // rather than gone: a plan whose buttons vanish mid-turn reads as a
                            // plan that has already been dealt with.
                            let isBusy = runtime.pendingPlanApproval != nil || runtime.isRunning
                            HStack(spacing: 8) {
                                Button {
                                    isShowingPlan = false
                                    runtime.implementPlan(entry.id)
                                } label: {
                                    Text(verbatim: t("native.assistant.chat.implementPlan", "Implement plan"))
                                }
                                .assistantGlassButton(prominent: true)
                                Button {
                                    isShowingPlan = false
                                    runtime.dismissPlan(entry.id)
                                } label: {
                                    Text(verbatim: t("native.assistant.chat.dismiss", "Dismiss"))
                                }
                                .assistantGlassButton()
                            }
                            .disabled(isBusy)
                            .help(
                                Text(
                                    verbatim: isBusy
                                        ? t("native.assistant.chat.waitForTurn", "Wait for the current turn to finish")
                                        : ""))
                        }
                    }
                    .padding(16)
                    .frame(width: 520)
                }
            )
        }
    }

    @MainActor
    private static func title(for state: ProposedPlan.State) -> String {
        switch state {
        case .drafting: t("native.assistant.chat.planWriting", "Writing a plan")
        case .proposed: t("native.assistant.chat.planReady", "Plan ready")
        case .accepted, .dismissed: t("native.assistant.chat.plan", "Plan")
        }
    }

    @MainActor
    private static func caption(for state: ProposedPlan.State) -> String? {
        switch state {
        case .drafting: nil
        case .proposed: t("native.assistant.chat.planImplementOrDismiss", "Implement or dismiss")
        case .accepted: t("native.assistant.chat.approved", "Approved")
        case .dismissed: t("native.assistant.chat.dismissed", "Dismissed")
        }
    }

    private static func needsAttention(for state: ProposedPlan.State) -> Bool {
        state == .proposed
    }
}

@available(macOS 26, *)
struct TodoListRow: View {
    let entry: TimelineEntry

    var body: some View {
        if case .todos(let steps) = entry.item.content, !steps.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "checklist")
                    Text(
                        verbatim: t(
                            "native.assistant.chat.todoCount", "{done} of {total} done",
                            [
                                "done": String(steps.count { $0.status == .done }),
                                "total": String(steps.count),
                            ]))
                }
                .font(.chat(.caption))
                .foregroundStyle(Chrome.secondaryText)
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: Self.symbol(for: step.status))
                            .foregroundStyle(step.status == .pending ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                        Text(step.text)
                            .foregroundStyle(step.status == .done ? .secondary : .primary)
                            .strikethrough(step.status == .done, color: .secondary)
                    }
                    .font(.chat(.callout))
                }
            }
            .padding(14)
            .background(
                .quaternary.opacity(0.32), in: .rect(cornerRadius: TimelineMetrics.pillRadius, style: .continuous)
            )
            // The card hugs its longest step, like the badges: the row takes the
            // width (less the badges' trailing room) only to lead-align the card and
            // give long steps a line to wrap at.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 96)
            // One checklist per turn: updates rewrite these steps in place, so
            // checking an item off animates the same list instead of adding a row.
            .animation(.snappy(duration: 0.2), value: steps)
        }
    }

    private static func symbol(for status: TodoStep.Status) -> String {
        switch status {
        case .pending: "circle"
        case .active: "circle.dotted.circle"
        case .done: "checkmark.circle.fill"
        }
    }
}

@available(macOS 26, *)
struct NoticeRow: View {
    let entry: TimelineEntry

    var body: some View {
        if case .notice(let notice) = entry.item.content {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: Self.symbol(for: notice.level))
                    .foregroundStyle(Self.color(for: notice.level))
                Text(notice.message)
                    .textSelection(.enabled)
                    .foregroundStyle(notice.level == .info ? .secondary : .primary)
            }
            .font(.chat(.callout))
            .padding(.leading, notice.level == .info ? 0 : TimelineMetrics.pillLeading)
            .padding(.trailing, notice.level == .info ? 0 : TimelineMetrics.pillTrailing)
            .padding(.vertical, notice.level == .info ? 0 : TimelineMetrics.pillVertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Self.background(for: notice.level),
                in: .rect(cornerRadius: TimelineMetrics.pillRadius, style: .continuous))
        }
    }

    private static func symbol(for level: Notice.Level) -> String {
        switch level {
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle"
        case .error: "exclamationmark.octagon"
        }
    }

    /// The theme's own status colours, like every other warning and failure in the app,
    /// rather than the system orange and red.
    private static func color(for level: Notice.Level) -> Color {
        switch level {
        case .info: .secondary
        case .warning: Chrome.warning
        case .error: Chrome.danger
        }
    }

    private static func background(for level: Notice.Level) -> Color {
        switch level {
        case .info: .clear
        case .warning: Chrome.warning.opacity(0.1)
        case .error: Chrome.danger.opacity(0.1)
        }
    }
}

@available(macOS 26, *)
struct TurnEndRow: View {
    let summary: TurnSummary
    /// Whether the turn produced a reply. Set by the timeline; when true the duration
    /// lives on the reply's hover line instead.
    let hasReply: Bool

    var body: some View {
        if !hasReply {
            Text(verbatim: Self.label(for: summary))
                .font(.chat(.caption))
                .foregroundStyle(Chrome.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @MainActor
    static func label(for summary: TurnSummary) -> String {
        let duration = RelativeTime.duration(summary.duration)
        return switch summary.status {
        case .completed, .running:
            t("native.assistant.chat.turnWorkedFor", "Worked for {duration}", ["duration": duration])
        case .interrupted:
            t("native.assistant.chat.turnStoppedAfter", "Stopped after {duration}", ["duration": duration])
        case .failed: t("native.assistant.chat.turnFailedAfter", "Failed after {duration}", ["duration": duration])
        }
    }
}

/// A finished turn folds to its final response; the chevron restores its full steps.
@available(macOS 26, *)
struct TurnFinishedBlock: View {
    let runtime: ThreadRuntime
    let summary: TurnSummary
    let userEntries: [TimelineEntry]
    /// Everything in the turn except the user message, the turn-end marker and
    /// reasoning. Pre-partitioned by the timeline, so rows never scan the thread.
    let content: [TimelineEntry]
    let workingDirectory: String?
    /// Whether the timeline reads chronologically (`chronologicalTimeline`): the turn
    /// opens on its full steps in arrival order and the chevron folds to the answer,
    /// rather than opening to the steps from the folded answer.
    let chronological: Bool

    @State private var isExpanded: Bool

    init(
        runtime: ThreadRuntime, summary: TurnSummary, userEntries: [TimelineEntry], content: [TimelineEntry],
        workingDirectory: String?, chronological: Bool
    ) {
        self.runtime = runtime
        self.summary = summary
        self.userEntries = userEntries
        self.content = content
        self.workingDirectory = workingDirectory
        self.chronological = chronological
        _isExpanded = State(initialValue: chronological)
    }
    @Environment(\.revealTimelineEnd) private var revealBox
    /// What the body last derived from the turn, keyed on its entries' identities and the
    /// fold: an evaluation with the same key reads it back instead of walking the turn
    /// again. Written after the body (see the `onChange` below), never in it.
    @State private var derived: (key: DerivedKey, value: Derived)?

    /// What `Derived` depends on: which entries the turn holds (each a class, so identity
    /// is enough) and whether the full steps are showing.
    private struct DerivedKey: Equatable {
        var ids: [ObjectIdentifier]
        var expanded: Bool
    }

    /// Everything the body derives from the turn's content, gathered in one pass per
    /// render instead of a filter per use.
    private struct Derived {
        /// Every reply with something to read, narration included, in order.
        var assistantEntries: [TimelineEntry] = []
        /// The turn's conclusive answer: the replies that follow its last tool call.
        /// Prose between tool calls narrates work the collapsed turn doesn't show, and
        /// stays with the steps behind the chevron. A turn that ended on a tool (stopped
        /// or failed mid-work) keeps the last words it said rather than showing nothing.
        var answerEntries: [TimelineEntry] = []
        var collapsedPlans: [TimelineEntry] = []
        /// Errors and warnings stay visible even when collapsed, so a failed turn
        /// never hides what went wrong. Plain info notices stay in the expanded view.
        var collapsedNotices: [TimelineEntry] = []
        var hasResponse = false
        /// The turn's full steps, built only while they are showing.
        var detailGroups: [TimelineGroup] = []

        @MainActor
        init(content: [TimelineEntry], expanded: Bool) {
            for entry in content {
                switch entry.kind {
                case .assistant:
                    // A message still streaming when its turn failed can be blank. Asked
                    // character by character, which stops at the first word: trimming made
                    // a second copy of every reply in the turn on every render of the block.
                    guard case .assistant(let message) = entry.item.content,
                        message.text.contains(where: { !$0.isWhitespace })
                    else { continue }
                    assistantEntries.append(entry)
                    answerEntries.append(entry)
                    hasResponse = true
                case .plan:
                    collapsedPlans.append(entry)
                case .notice:
                    if case .notice(let notice) = entry.item.content, notice.level != .info {
                        collapsedNotices.append(entry)
                    }
                case .tool:
                    // Reaching for a tool ends the answer so far: whatever the model says
                    // next is about the work, until it stops calling tools and concludes.
                    // Plans, notices and checklists don't interrupt it.
                    answerEntries.removeAll(keepingCapacity: true)
                default:
                    break
                }
            }
            if answerEntries.isEmpty, let last = assistantEntries.last { answerEntries = [last] }
            if !collapsedPlans.isEmpty || !collapsedNotices.isEmpty { hasResponse = true }
            if expanded {
                detailGroups = TimelineGroup.build(content, showReasoning: false)
            }
        }
    }

    var body: some View {
        let key = DerivedKey(ids: content.map(ObjectIdentifier.init), expanded: isExpanded)
        let derived =
            (self.derived?.key == key ? self.derived?.value : nil) ?? Derived(content: content, expanded: isExpanded)
        let showsBody = isExpanded ? !derived.detailGroups.isEmpty : derived.hasResponse
        VStack(alignment: .leading, spacing: 0) {
            ForEach(userEntries) { entry in
                UserMessageRow(entry: entry, runtime: runtime)
                    .padding(.bottom, TimelineMetrics.rowSpacing)
            }
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    isExpanded.toggle()
                    if isExpanded { revealBox?.action() }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: TurnEndRow.label(for: summary))
                        .font(.chat(.callout))
                        .foregroundStyle(Chrome.secondaryText)
                    Image(systemName: "chevron.right")
                        .font(.chat(.caption2, weight: .semibold))
                        .foregroundStyle(Chrome.secondaryText)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(
                Text(
                    verbatim: isExpanded
                        ? t("native.assistant.chat.hideTurnSteps", "Hide this turn's steps")
                        : t("native.assistant.chat.showTurnSteps", "Show this turn's steps"))
            )
            .accessibilityLabel(
                Text(
                    verbatim: isExpanded
                        ? t("native.assistant.chat.hideTurnSteps", "Hide this turn's steps")
                        : t("native.assistant.chat.showTurnSteps", "Show this turn's steps")))

            if showsBody {
                Divider()
                    .opacity(0.6)
                    // Half a row gap on each side, so the header and the body sit one
                    // row gap apart with the rule in between.
                    .padding(.vertical, TimelineMetrics.rowSpacing / 2)

                if isExpanded {
                    VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
                        ForEach(derived.detailGroups) { group in
                            switch group {
                            case .single(let entry):
                                switch entry.kind {
                                case .assistant:
                                    AssistantMessageRow(entry: entry, summary: nil, runtime: runtime)
                                case .tool:
                                    WorkGroup(entries: [entry], workingDirectory: workingDirectory)
                                case .plan:
                                    PlanCard(entry: entry, runtime: runtime)
                                case .todos:
                                    TodoListRow(entry: entry)
                                case .notice:
                                    NoticeRow(entry: entry)
                                case .user, .reasoning, .turnEnd:
                                    EmptyView()
                                }
                            case .work(_, let entries, let startsCollapsed):
                                WorkGroup(
                                    entries: entries, workingDirectory: workingDirectory,
                                    startsCollapsed: startsCollapsed)
                            }
                        }
                    }
                    .padding(14)
                    .background {
                        RoundedRectangle(cornerRadius: TimelineMetrics.pillRadius, style: .continuous)
                            .fill(.quaternary.opacity(0.32))
                    }
                    .padding(.bottom, derived.hasResponse ? TimelineMetrics.rowSpacing : 0)
                } else if derived.hasResponse {
                    VStack(alignment: .leading, spacing: TimelineMetrics.rowSpacing) {
                        ForEach(derived.answerEntries) { entry in
                            if case .assistant(let message) = entry.item.content, !message.text.isEmpty {
                                // The answer of a folded turn: the same menu as a reply row.
                                FoldedAnswerView(text: message.text, runtime: runtime)
                            }
                        }
                        ForEach(derived.collapsedPlans) { entry in
                            PlanCard(entry: entry, runtime: runtime)
                        }
                        ForEach(derived.collapsedNotices) { entry in
                            NoticeRow(entry: entry)
                        }
                    }
                    .padding(.bottom, TimelineMetrics.rowSpacing)
                }

            }
        }
        // The derivation the body just made, kept for the evaluations until the key moves.
        .onChange(of: key, initial: true) { _, _ in
            if self.derived?.key != key { self.derived = (key, derived) }
        }
    }
}
