import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): localized composer UI text; separated UI module with macOS 26 availability; Keep the assistant composer and Minecraft server configuration file mentions; remove Hydra, commands, usage, projects, and Git. Not the original Droppy Code.
import AppKit
import SwiftUI

@available(macOS 26, *)
struct ComposerArea: View {
    let runtime: ThreadRuntime
    /// The folder the thread works in, for the `@` file index. Read once by the chat and
    /// handed down, so the composer never observes the server directory itself.
    let workingDirectory: String?
    /// Floating panels are narrow: the model chip collapses to the provider's icon.
    var compactModelChip: Bool = false
    /// Whether the box takes typing focus as it appears; a floating panel's does not.
    var takesFocusOnAppear = true
    @State private var changesPopover = DiffPopoverCoordinator()
    @State private var isChangesPresented = false
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false

    var body: some View {
        areaContent
            .frame(maxWidth: 820)
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .animation(Chrome.panelSlide, value: runtime.approvals.map(\.id))
    }

    private var areaContent: some View {
        VStack(spacing: 12) {
            ForEach(runtime.approvals) { request in
                ApprovalCard(request: request, runtime: runtime)
            }
            VStack(alignment: .center, spacing: -ServerChangesTab.overlap) {
                TabSlot(
                    runtime: runtime, isChangesPresented: $isChangesPresented, openChanges: openChanges,
                    setAnchor: changesPopover.setAnchor
                )
                .zIndex(0)
                ComposerView(
                    runtime: runtime, workingDirectory: workingDirectory, compactModelChip: compactModelChip,
                    takesFocusOnAppear: takesFocusOnAppear
                )
                .zIndex(1)
            }
            .background {
                AttachmentAnchorCapture { changesPopover.setFallbackAnchor($0) }
            }
            .onAppear {
                changesPopover.sync(
                    isVisible: isChangesPresented, runtime: runtime,
                    onDismiss: {
                        isChangesPresented = false
                    })
            }
            .onChange(of: runtime.threadID) { _, _ in
                isChangesPresented = false
                changesPopover.sync(
                    isVisible: false, runtime: runtime,
                    onDismiss: {
                        isChangesPresented = false
                    })
            }
            .onChange(of: isChangesPresented) { _, visible in
                changesPopover.sync(
                    isVisible: visible, runtime: runtime,
                    onDismiss: {
                        isChangesPresented = false
                    })
            }
            .onChange(of: runtime.proposedChanges.map(\.id)) { _, changes in
                if changes.isEmpty {
                    isChangesPresented = false
                    changesPopover.close()
                }
            }
            .onDisappear {
                isChangesPresented = false
                changesPopover.close()
            }
        }
    }

    private func openChanges() {
        isChangesPresented = true
    }
}

/// The tab above the pill: the queue while any follow-ups are queued, else the
/// changes tab. The agent's questions are badges in the conversation now.
/// Reading them here keeps stats refreshes and question arrivals off the area,
/// whose body watches approvals alone.
@available(macOS 26, *)
private struct TabSlot: View {
    let runtime: ThreadRuntime
    @Binding var isChangesPresented: Bool
    let openChanges: () -> Void
    let setAnchor: (NSView) -> Void

    var body: some View {
        // Queued prompts and proposed server changes share one slot above the box.
        if !runtime.followUps.isEmpty || !runtime.proposedChanges.isEmpty {
            ZStack(alignment: .bottom) {
                if !runtime.followUps.isEmpty {
                    FollowUpQueueTab(runtime: runtime)
                        .transition(.softAppear)
                } else {
                    ServerChangesTab(
                        changes: runtime.proposedChanges, isPresented: $isChangesPresented, anchor: setAnchor,
                        action: openChanges
                    )
                    .transition(.softAppear)
                }
            }
        }
    }
}

/// Proposed server file changes share the tab slot with queued follow-ups.
@available(macOS 26, *)
private struct ServerChangesTab: View {
    static let overlap: CGFloat = 6

    let changes: [ProposedChange]
    @Binding var isPresented: Bool
    let anchor: (NSView) -> Void
    let action: () -> Void

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous)
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(Chrome.inlineIconFont)
                    .foregroundStyle(Chrome.secondaryText)
                Text(
                    verbatim: changes.count == 1
                        ? t("native.assistant.composer.server_changes.one", "1 server change")
                        : t(
                            "native.assistant.composer.server_changes.other", "{count} server changes",
                            ["count": "\(changes.count)"])
                )
                .foregroundStyle(Chrome.primaryText.opacity(0.9))
            }
            .font(.system(.callout, weight: .medium).monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.top, 7)
            .padding(.bottom, 7 + Self.overlap)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .modifier(ServerChangesTabSurface())
        .background { AttachmentAnchorCapture(onResolve: anchor) }
        .fixedSize()
        .help(
            Text(
                verbatim: isPresented
                    ? t("native.assistant.composer.server_changes.hide", "Hide proposed server changes")
                    : t("native.assistant.composer.server_changes.show", "Show proposed server changes"))
        )
        .accessibilityLabel(
            Text(
                verbatim: changes.count == 1
                    ? t("native.assistant.composer.server_changes.accessibility_one", "1 proposed server file change")
                    : t(
                        "native.assistant.composer.server_changes.accessibility_other",
                        "{count} proposed server file changes", ["count": "\(changes.count)"])))
    }
}

@available(macOS 26, *)
private struct ServerChangesTabSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false

    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous)
        let isDark = colorScheme == .dark
        if !performanceMode {
            content
                .assistantGlass(.topRounded(12), interactive: true)
                .background {
                    shape
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                        .background(shape.fill(Color(nsColor: .windowBackgroundColor)))
                }
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.overlay(isDark ? 0.14 : 0.08), lineWidth: 1)
                }
        } else {
            content
                .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.overlay(isDark ? 0.14 : 0.08), lineWidth: 1)
                }
        }
    }
}

@available(macOS 26, *)
struct ComposerView: View {
    @Environment(AppModel.self) private var model
    /// Plain reference: the pill itself never binds the draft, so a keystroke only
    /// reaches the text column and the send button's draft reader below.
    let runtime: ThreadRuntime
    let workingDirectory: String?
    /// Floating panels are narrow: the model chip collapses to the provider's icon.
    var compactModelChip: Bool = false
    var takesFocusOnAppear = true

    @State private var controller = ComposerController()
    @State private var suggestions = SuggestionState()
    /// Escape closed the list; the next caret move may open it again.
    @State private var dismissedSuggestions = false
    @State private var historyIndex: Int?
    @State private var showingRecents = false
    @State private var fileIndex = FileIndex()
    /// Why an attach did not take everything it was handed. Shown over the text for a few
    /// seconds: files used to be dropped at the cap with nothing said about it.
    @State private var attachmentNotice: String?

    /// How many files one message carries.
    static let maxAttachments = Storage.attachmentLimit

    var body: some View {
        // Layout only: the resolved thread and help strings are plain values handed down,
        // so neither a keystroke nor a thread write re-evaluates the pill itself.
        let thread = model.thread(runtime.threadID)
        // One pill: the text on the left, the controls tucked into its trailing end. The
        // controls sit on the pill's bottom line, so they stay put while the text grows upward.
        HStack(alignment: .bottom, spacing: 8) {
            ComposerTextColumn(
                runtime: runtime,
                controller: controller,
                placeholder: placeholder(for: thread),
                takesFocusOnAppear: takesFocusOnAppear,
                attachmentNotice: attachmentNotice,
                onKey: handleKey,
                onAttach: attach,
                onCursorChange: cursorMoved(to:),
                onBlur: blur
            )
            // A single line of text is as tall as the send button, so an empty pill is 44 high.
            .padding(.vertical, 4)

            if let thread {
                ComposerControls(
                    runtime: runtime,
                    thread: thread,
                    compact: compactModelChip,
                    recentDownloadsPicker: model.settings.recentDownloadsPicker,
                    showingRecents: $showingRecents,
                    onAttach: { attach($0.map(AttachmentSource.file)) },
                    onChooseFiles: chooseFiles,
                    onSend: send
                )
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        // While a turn runs, accent dots flow along the pill's bottom two-fifths, behind
        // the text. They must live inside the glass content: a glass view renders in its
        // own pass above ordinary siblings, so glass as a separate background layer
        // covered the composer instead of sitting under it.
        .background {
            ComposerWorkingDotsSlot(runtime: runtime)
        }
        .modifier(ComposerSurface())
        // The pill's width glides as the panels take or give room; the text view and the
        // controls move as one with the glass rather than each on their own frame.
        .geometryGroup()
        .onChange(of: suggestions) { _, new in
            if new.isVisible {
                controller.showSuggestions(AnyView(suggestionMenu()), itemCount: new.items.count)
            } else {
                controller.hideSuggestions()
            }
        }
        .onDisappear { controller.hideSuggestions() }
        .onChange(of: runtime.threadID) { _, _ in controller.hideSuggestions() }
        .task(id: workingDirectory) {
            if let workingDirectory { await fileIndex.prepare(workingDirectory) }
        }
        // The notice says its piece and goes; a second drop restarts the wait.
        .task(id: attachmentNotice) {
            guard attachmentNotice != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(Chrome.panelSlide) { attachmentNotice = nil }
        }
    }

    private func blur() {
        // Clicking a row focuses the popover; only dismiss when
        // focus truly left both the text and the suggestions.
        if !controller.isClickInsideSuggestions() {
            // A search still under way for the last keystroke would put
            // the popover back over a field that no longer has focus.
            controller.suggestionRefresh?.cancel()
            suggestions = SuggestionState()
        }
    }

    /// The @ list hosted in a caret-anchored NSPopover (see ComposerController).
    @ViewBuilder
    private func suggestionMenu() -> some View {
        ScrollViewReader { proxy in
            PopoverMenu {
                PopoverSectionHeader(
                    t("native.assistant.composer.files.server_config_header", "Server configuration files"))
                ForEach(suggestions.items.indices, id: \.self) { index in
                    let item = suggestions.items[index]
                    SuggestionPopoverRow(
                        item: item,
                        isSelected: index == suggestions.selected,
                        select: { suggestions.selected = index },
                        pick: { pick(item) }
                    )
                    .id(index)
                }
            }
            .onChange(of: suggestions.selected) { _, selected in proxy.scrollTo(selected) }
        }
    }

    private func placeholder(for thread: ChatThread?) -> String {
        guard let thread else { return "" }
        if thread.interactionMode == .plan {
            return t("native.assistant.composer.placeholder.plan", "Describe what you want to plan")
        }
        return t(
            "native.assistant.composer.placeholder.chat",
            "Ask {provider}. Use @ to mention server configuration files",
            ["provider": thread.provider.displayName]
        )
    }

    // MARK: - Keys

    private func handleKey(_ key: ComposerKey) -> Bool {
        if suggestions.isVisible {
            switch key {
            case .up:
                suggestions.selected = max(0, suggestions.selected - 1)
                return true
            case .down:
                suggestions.selected = min(suggestions.items.count - 1, suggestions.selected + 1)
                return true
            case .tab, .submit, .steer:
                pick(suggestions.items[suggestions.selected])
                return true
            case .escape:
                dismissedSuggestions = true
                suggestions = SuggestionState()
                return true
            case .deleteAtStart:
                return false
            }
        }
        switch key {
        case .submit:
            send()
            return true
        case .steer:
            steer()
            return true
        case .up:
            return recall(older: true)
        case .down:
            return recall(older: false)
        case .escape:
            guard runtime.isRunning else { return false }
            runtime.takeBackRunningTurn()
            return true
        case .tab:
            return false
        case .deleteAtStart:
            if !runtime.draft.quotes.isEmpty {
                withAnimation(Chrome.panelSlide) { _ = runtime.draft.quotes.removeLast() }
                return true
            }
            return false
        }
    }

    private func send() {
        guard !runtime.draft.isEmpty else { return }
        historyIndex = nil
        suggestions = SuggestionState()
        if runtime.isRunning {
            runtime.interruptAndSend()
        } else {
            runtime.send()
        }
    }

    /// Command-Return queues the draft behind a running turn; while idle it sends.
    private func steer() {
        guard !runtime.draft.isEmpty else { return }
        historyIndex = nil
        suggestions = SuggestionState()
        if runtime.canQueue {
            runtime.queueDraftAsFollowUp()
        } else {
            runtime.send()
        }
    }

    private func recall(older: Bool) -> Bool {
        let prompts = runtime.sentPrompts.filter { !$0.isEmpty }
        guard !prompts.isEmpty, runtime.draft.attachments.isEmpty else { return false }
        let text = runtime.draft.text
        let recalledIndex = historyIndex.flatMap { prompts.indices.contains($0) && prompts[$0] == text ? $0 : nil }
        guard text.isEmpty || recalledIndex != nil else { return false }
        if older {
            let next = (recalledIndex ?? prompts.count) - 1
            guard next >= 0 else { return true }
            historyIndex = next
            runtime.draft.text = prompts[next]
        } else {
            guard let index = recalledIndex else { return false }
            if index + 1 < prompts.count {
                historyIndex = index + 1
                runtime.draft.text = prompts[index + 1]
            } else {
                historyIndex = nil
                runtime.draft.text = ""
            }
        }
        return true
    }

    // MARK: - Suggestions

    /// One refresh per keystroke. The text view reports a keystroke twice, as the change and
    /// as the caret's move, and each report scored the whole file index; the earlier refresh
    /// is dropped and the one that runs reads the caret where it is then.
    private func cursorMoved(to _: Int) {
        dismissedSuggestions = false
        if !runtime.draft.text.isEmpty { runtime.warmSession() }
        controller.suggestionRefresh?.cancel()
        controller.suggestionRefresh = Task { @MainActor in
            guard !dismissedSuggestions else { return }
            await refreshSuggestions(cursor: controller.cursorLocation)
        }
    }

    private func refreshSuggestions(cursor: Int) async {
        let text = runtime.draft.text as NSString
        guard cursor > 0, cursor <= text.length else {
            if suggestions.isVisible { suggestions = SuggestionState() }
            return
        }
        var start = cursor
        while start > 0 {
            let character = text.character(at: start - 1)
            if character == 0x20 || character == 0x0A || character == 0x09 { break }
            start -= 1
        }
        let range = NSRange(location: start, length: cursor - start)
        let word = text.substring(with: range)
        var items: [Suggestion] = []
        if word.hasPrefix("@") {
            let paths = await fileIndex.search(String(word.dropFirst()))
            // The caret moved on while the index was searched: the newer keystroke's refresh
            // is under way, and this answer is for a word that is gone.
            guard !Task.isCancelled else { return }
            items = paths.map { path in
                Suggestion(value: "@\(path) ", title: (path as NSString).lastPathComponent, detail: path, symbol: "doc")
            }
        }
        guard !items.isEmpty else {
            if suggestions.isVisible { suggestions = SuggestionState() }
            return
        }
        let selected = suggestions.range.location == range.location ? min(suggestions.selected, items.count - 1) : 0
        suggestions = SuggestionState(range: range, items: items, selected: selected)
    }

    private func pick(_ suggestion: Suggestion) {
        let range = suggestions.range
        suggestions = SuggestionState()
        controller.replaceCharacters(in: range, with: suggestion.value)
        controller.focus()
    }

    // MARK: - Attachments

    /// Files and images go through `Storage.attach`: the slots are counted here, the
    /// copies and transcodes run off the main actor, and what lands past the cap is said.
    private func attach(_ sources: [AttachmentSource]) {
        let room = max(0, Self.maxAttachments - runtime.draft.attachments.count)
        let dropped = sources.count - min(sources.count, room)
        Storage.attach(sources, to: Bindable(runtime).draft.attachments)
        if dropped > 0 {
            let isImage =
                sources.count == 1
                && {
                    if case .image = sources[0] { return true }
                    return false
                }()
            note(
                isImage
                    ? t(
                        "native.assistant.composer.attachments.image_limit",
                        "The image was left out: a message holds {max} attachments", ["max": "\(Self.maxAttachments)"])
                    : dropped == 1
                        ? t(
                            "native.assistant.composer.attachments.file_limit_one",
                            "One file was left out: a message holds {max} attachments",
                            ["max": "\(Self.maxAttachments)"])
                        : t(
                            "native.assistant.composer.attachments.file_limit_other",
                            "{count} files were left out: a message holds {max} attachments",
                            ["count": "\(dropped)", "max": "\(Self.maxAttachments)"]))
        }
        controller.focus()
    }

    private func note(_ message: String) {
        withAnimation(Chrome.panelSlide) { attachmentNotice = message }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = t("native.assistant.composer.files.attach", "Attach")
        guard panel.runModal() == .OK else { return }
        attach(panel.urls.map(AttachmentSource.file))
    }
}

// MARK: - Pill

/// The pill's text side: the attachment strip, the notice and the text view. It owns the
/// draft-text binding and the growth math, so a keystroke never reaches the pill itself.
@available(macOS 26, *)
private struct ComposerTextColumn: View {
    @Environment(WindowLiveResize.self) private var liveResize
    @Bindable var runtime: ThreadRuntime
    let controller: ComposerController
    let placeholder: String
    let takesFocusOnAppear: Bool
    let attachmentNotice: String?
    let onKey: (ComposerKey) -> Bool
    let onAttach: ([AttachmentSource]) -> Void
    let onCursorChange: (Int) -> Void
    let onBlur: () -> Void

    @State private var textHeight: CGFloat = 20

    private static let minComposerHeight: CGFloat = 20
    private static let maxComposerLines = 5
    private static var maxComposerHeight: CGFloat {
        let font = NSFont.systemFont(ofSize: 14)
        let line = ceil(font.ascender - font.descender + font.leading)
        // Matches ComposerTextView's textContainerInset.height * 2.
        return line * CGFloat(maxComposerLines) + 4
    }

    private var composerHeight: CGFloat {
        min(max(textHeight, Self.minComposerHeight), Self.maxComposerHeight)
    }

    var body: some View {
        // Spacing 0 and the strip carries its own gap: the strip reads the draft
        // itself, so it stays a zero-height subview while there is nothing attached
        // and the composer never has to look at the draft to decide whether to
        // stack it. Reading the draft here would re-render the text view on every
        // keystroke, since text and attachments are one observable property.
        VStack(alignment: .leading, spacing: 0) {
            DraftChips(runtime: runtime)
            DraftAttachments(runtime: runtime)
            if let attachmentNotice {
                Text(verbatim: attachmentNotice)
                    .font(.system(.subheadline))
                    .foregroundStyle(Chrome.warning)
                    .lineLimit(1)
                    .padding(.bottom, 6)
                    .transition(.softAppear)
            }
            ComposerTextView(
                text: $runtime.draft.text,
                height: $textHeight,
                placeholder: placeholder,
                controller: controller,
                onKey: onKey,
                onAttach: onAttach,
                onCursorChange: onCursorChange,
                onBlur: onBlur,
                takesFocusOnAppear: takesFocusOnAppear
            )
            // The text view itself takes its new height at once, so it lays out
            // every line with nothing to scroll; only the clip around it grows
            // and shrinks. Animating the scroll view's own frame made AppKit
            // scroll the caret into a too-short view and then snap back.
            .frame(height: composerHeight)
            .transaction { $0.animation = nil }
            .frame(height: composerHeight, alignment: .top)
            .clipped()
            // While the window is being dragged the box's height follows the rewrap at once; a spring restarted per frame lagged it behind the window.
            .animation(liveResize.isReshaping ? nil : .smooth(duration: 0.28), value: composerHeight)
        }
    }
}

/// The pill's trailing controls: the attach button, the model chip, and send. It takes
/// the resolved thread as a plain value, so a thread
/// write repaints the controls without reaching the pill or the text.
@available(macOS 26, *)
private struct ComposerControls: View {
    let runtime: ThreadRuntime
    let thread: ChatThread
    let compact: Bool
    let recentDownloadsPicker: Bool
    @Binding var showingRecents: Bool
    let onAttach: ([URL]) -> Void
    let onChooseFiles: () -> Void
    let onSend: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                if recentDownloadsPicker {
                    showingRecents.toggle()
                } else {
                    onChooseFiles()
                }
            } label: {
                Image(systemName: "paperclip")
                    .font(Chrome.iconFont)
            }
            .buttonStyle(.chip(active: showingRecents))
            .focusable(false)
            .help(Text(verbatim: t("native.assistant.composer.files.attach_button", "Attach files")))
            .accessibilityLabel(Text(verbatim: t("native.assistant.composer.files.attach_button", "Attach files")))
            .popover(isPresented: $showingRecents, arrowEdge: .bottom) {
                DownloadsPopover(
                    pick: {
                        showingRecents = false
                        onAttach([$0])
                    },
                    chooseOther: {
                        showingRecents = false
                        onChooseFiles()
                    }
                )
            }
            ModelEffortSlot(runtime: runtime, thread: thread, compact: compact)
            SendButton(runtime: runtime, send: onSend)
        }
        .fixedSize()
    }
}

/// The working dots behind the text. Reading `isRunning` here keeps the pill's body
/// off the run flag, so starting and stopping a turn repaints the dots alone.
@available(macOS 26, *)
private struct ComposerWorkingDotsSlot: View {
    let runtime: ThreadRuntime
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false

    var body: some View {
        if performanceMode {
            EmptyView()
        } else if runtime.isRunning {
            ComposerWorkingDots()
                .frame(height: 24)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .transition(.opacity.animation(.easeInOut(duration: 0.4)))
        }
    }
}

// MARK: - Controls

/// The model and effort chip. It reads the thread's turns itself rather than taking a flag
/// from the composer: turn records change several times per turn, and the composer would
/// re-render whole for each change.
@available(macOS 26, *)
private struct ModelEffortSlot: View {
    let runtime: ThreadRuntime
    let thread: ChatThread
    let compact: Bool

    var body: some View {
        ModelEffortButton(thread: thread, hasHistory: !runtime.turns.isEmpty, compact: compact)
    }
}

@available(macOS 26, *)
private struct SendButton: View {
    let runtime: ThreadRuntime
    let send: () -> Void

    var body: some View {
        SendRunState(runtime: runtime, send: send)
    }
}

/// The send/run state reader: watches `isRunning`, so starting and
/// stopping a turn repaint the button without ever looking at the draft text.
@available(macOS 26, *)
private struct SendRunState: View {
    let runtime: ThreadRuntime
    let send: () -> Void

    var body: some View {
        let isRunning = runtime.isRunning
        SendDraftState(runtime: runtime, isRunning: isRunning, send: send)
    }
}

/// The draft-empty reader: watches `draft.isEmpty` alone, so a keystroke toggles the
/// button without re-running the running-state reader above it.
@available(macOS 26, *)
private struct SendDraftState: View {
    let runtime: ThreadRuntime
    let isRunning: Bool
    let send: () -> Void

    var body: some View {
        let draftEmpty = runtime.draft.isEmpty
        let isEnabled = isRunning || !draftEmpty
        Button {
            if isRunning { runtime.interrupt() } else { send() }
        } label: {
            Image(systemName: isRunning ? "stop.fill" : "arrow.up")
                .font(Chrome.iconFont)
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .background(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!isEnabled)
        .padding(.leading, 4)
        .help(
            Text(
                verbatim: isRunning
                    ? t("native.assistant.composer.send.stop", "Stop")
                    : t("native.assistant.composer.send.help", "Send (Return)"))
        )
        .accessibilityLabel(
            Text(
                verbatim: isRunning
                    ? t("native.assistant.composer.send.stop", "Stop")
                    : t("native.assistant.composer.send.label", "Send")))
    }
}

@available(macOS 26, *)
private struct DraftChips: View {
    let runtime: ThreadRuntime

    private struct ChipKey: Equatable {
        var quoteIDs: [UUID]
    }

    var body: some View {
        let quotes = runtime.draft.quotes
        if !quotes.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quotes) { quote in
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
                            Button {
                                withAnimation(Chrome.panelSlide) {
                                    runtime.draft.quotes.removeAll { $0.id == quote.id }
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(.caption2, weight: .bold))
                                    .foregroundStyle(Chrome.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .focusable(false)
                            .help(Text(verbatim: t("native.assistant.composer.quote.remove", "Remove quote")))
                            .accessibilityLabel(
                                Text(verbatim: t("native.assistant.composer.quote.remove", "Remove quote")))
                        }
                        .modifier(ChipChrome())
                        .help(quote.text)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.bottom, 8)
            .transition(
                .modifier(active: ChipRowCollapse(collapsed: true), identity: ChipRowCollapse(collapsed: false))
            )
            .animation(Chrome.panelSlide, value: ChipKey(quoteIDs: quotes.map(\.id)))
        }
    }
}

/// The chip row's arrival and departure: it opens from and closes to nothing, clipped
/// from the bottom and fading, on the transaction's own animation. A fade in place
/// left the row hanging over the text view as that slid up into its room, so the
/// placeholder seemed to fade in through the chip.
@available(macOS 26, *)
private struct ChipRowCollapse: ViewModifier {
    let collapsed: Bool

    func body(content: Content) -> some View {
        content
            .frame(height: collapsed ? 0 : nil, alignment: .top)
            .clipped()
            .opacity(collapsed ? 0 : 1)
    }
}

/// The capsule behind a quoted reply chip in the chat box and on the sent message.
@available(macOS 26, *)
struct ChipChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.leading, 9)
            .padding(.trailing, 7)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(Chrome.overlay(0.12)))
    }
}

@available(macOS 26, *)
private struct DraftAttachments: View {
    let runtime: ThreadRuntime

    /// Same shape as the chat strip: one preview panel for the strip, so every
    /// draft photo opens in a single tap.
    @State private var preview = AttachmentPreviewSlot()
    @State private var drawn: Set<Attachment.ID> = []

    var body: some View {
        let attachments = runtime.draft.attachments
        if !attachments.isEmpty {
            strip(attachments)
                // The strip's own gap to the text below it: the composer stacks with no
                // spacing, so an empty strip takes no room at all.
                .padding(.bottom, 8)
        }
    }

    private func strip(_ attachments: [Attachment]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // The delete badge straddles the thumbnail's far top-right corner.
            // The cell's own top/trailing padding reserves that overhang, so the
            // badge sits inside its own cell — never in the gap where a later
            // sibling could cover it — and every photo stays deletable. On top
            // only the 2 pt the badge's circle shows above the photo: the pill
            // already leaves 12 above the strip, and 12 + 2 puts the photo 14
            // from the pill's top edge, the same inset it has from the leading
            // edge, where it lines up with the text.
            HStack(spacing: 0) {
                ForEach(attachments) { attachment in
                    AttachmentArrival(isNew: !drawn.contains(attachment.id)) {
                        AttachmentThumbnail(attachment: attachment, size: 48, preview: preview)
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    runtime.draft.attachments.removeAll { $0.id == attachment.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                                .focusable(false)
                                .offset(x: 6, y: -6)
                                .accessibilityLabel(
                                    Text(
                                        verbatim: t(
                                            "native.assistant.composer.attachments.remove",
                                            "Remove {name}",
                                            ["name": attachment.name]
                                        )))
                            }
                            .padding(.top, 2)
                            .padding(.trailing, 8)
                    }
                    .onAppear { drawn.insert(attachment.id) }
                }
            }
            .background {
                AttachmentAnchorCapture { preview.setAnchor($0) }
            }
        }
        .onChange(of: attachments) {
            preview.retire(except: Set(attachments.map(\.id)))
        }
        .onDisappear { preview.close() }
    }
}

// MARK: - Suggestions

@available(macOS 26, *)
struct SuggestionState: Equatable {
    var range = NSRange(location: 0, length: 0)
    var items: [Suggestion] = []
    var selected = 0

    var isVisible: Bool { !items.isEmpty }
}

@available(macOS 26, *)
struct Suggestion: Identifiable, Equatable {
    var value: String
    var title: String
    var detail: String
    var symbol: String
    var id: String { value }
}

@available(macOS 26, *)
private struct SuggestionPopoverRow: View {
    let item: Suggestion
    let isSelected: Bool
    let select: () -> Void
    let pick: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .font(.system(.callout))
                    .frame(width: 16)
                Text(verbatim: item.title)
                    .font(.system(.body))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 16)
                Text(verbatim: item.detail)
                    .font(.system(.callout))
                    .foregroundStyle(Chrome.secondaryText)
                    .lineLimit(1)
            }
            .foregroundStyle(Chrome.primaryText)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected || isHovering ? Chrome.overlay(0.1) : Color.clear)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering in
            withAnimation(Chrome.hover) { isHovering = hovering }
            if hovering { select() }
        }
    }
}

/// Paths in the working directory for `@` mentions.
@available(macOS 26, *)
@MainActor
@Observable
final class FileIndex {
    nonisolated private struct Entry: Sendable {
        var path: String
        var lowercased: String
        var name: String
        /// How much the path's length costs its score, taken at build time: a Swift string's
        /// count walks the whole string, and the search used to take it for every match.
        var lengthPenalty: Int
        /// Whether the path is plain ASCII, so the scan can match on its bytes.
        var isASCII: Bool
    }

    @ObservationIgnored private var entries: [Entry] = []
    @ObservationIgnored private var directory: String?

    /// Built indexes per directory, shared by every composer. A stale index is served and rebuilt behind it.
    /// A composer that finds its directory already building joins that build rather than
    /// waiting on nothing; two builds run at most, and two indexes are kept.
    private static var built = RecentCache<String, (entries: [Entry], builtAt: Date)>(limit: 2)
    private static var building: [String: Task<[Entry], Never>] = [:]
    private static let freshness: TimeInterval = 60

    func prepare(_ directory: String) async {
        guard !Task.isCancelled else { return }
        self.directory = directory
        while !Task.isCancelled, self.directory == directory {
            if let cached = Self.built.value(for: directory) {
                entries = cached.entries
                guard Date.now.timeIntervalSince(cached.builtAt) > Self.freshness else { return }
            } else {
                entries = []
            }
            let task: Task<[Entry], Never>
            if let pending = Self.building[directory] {
                task = pending
            } else if Self.building.count >= 2, let pending = Self.building.values.first {
                _ = await pending.value
                continue
            } else {
                task = Task {
                    let fresh = await Self.build(directory)
                    Self.built.insert((fresh, .now), for: directory)
                    Self.building.removeValue(forKey: directory)
                    return fresh
                }
                Self.building[directory] = task
            }
            let fresh = await task.value
            guard !Task.isCancelled, self.directory == directory else { return }
            entries = fresh
            return
        }
    }

    @concurrent
    private nonisolated static func build(_ directory: String) async -> [Entry] {
        await list(directory).map { path in
            let lowercased = path.lowercased()
            return Entry(
                path: path,
                lowercased: lowercased,
                name: (lowercased as NSString).lastPathComponent,
                lengthPenalty: min(path.count, 99),
                isASCII: lowercased.utf8.allSatisfy { $0 < 128 }
            )
        }
    }

    /// The best matches for a query. Scored off the main actor so each keystroke after an
    /// `@` mention does not hold the main thread. The caller drops the answer
    /// when the caret has moved on (the task is cancelled), so the scan stops early too.
    func search(_ query: String, limit: Int = 8) async -> [String] {
        let needle = query.lowercased()
        guard !needle.isEmpty else { return entries.prefix(limit).map(\.path) }
        return await Self.search(needle, in: entries, limit: limit)
    }

    @concurrent
    private nonisolated static func search(_ needle: String, in entries: [Entry], limit: Int) async -> [String] {
        // The best `limit` so far, highest score first. An insertion into a list this short
        // beats collecting every match and sorting them all.
        guard limit > 0 else { return [] }
        var best: [(path: String, score: Int)] = []
        best.reserveCapacity(min(limit, entries.count) + 1)
        let isASCII = needle.utf8.allSatisfy { $0 < 128 }
        for (offset, entry) in entries.enumerated() {
            if offset % 2_048 == 0, Task.isCancelled { return [] }
            let ascii = isASCII && entry.isASCII
            let score: Int
            if entry.name == needle {
                score = 1_000
            } else if entry.name.hasPrefix(needle) {
                score = 800
            } else if contains(needle, in: entry.name, ascii: ascii) {
                score = 600
            } else if contains(needle, in: entry.lowercased, ascii: ascii) {
                score = 400
            } else if isSubsequence(needle, of: entry.lowercased, ascii: ascii) {
                score = 100
            } else {
                continue
            }
            let scored = score - entry.lengthPenalty
            if best.count == limit, scored <= best[limit - 1].score { continue }
            let index = best.firstIndex { $0.score < scored } ?? best.count
            best.insert((entry.path, scored), at: index)
            if best.count > limit { best.removeLast() }
        }
        return best.map(\.path)
    }

    /// Substring search on the bytes when both sides are ASCII: `String.contains` walks
    /// graphemes, and it ran twice per entry per keystroke, which was most of a scan. A
    /// carriage return in the path is the one byte a grapheme can span, so it takes the
    /// slow path, as in `isSubsequence`.
    private nonisolated static func contains(_ needle: String, in haystack: String, ascii: Bool) -> Bool {
        guard ascii else { return haystack.contains(needle) }
        let found: Bool? =
            haystack.utf8.withContiguousStorageIfAvailable { bytes in
                needle.utf8.withContiguousStorageIfAvailable { pattern -> Bool? in
                    guard let base = bytes.baseAddress, let start = pattern.baseAddress else { return nil }
                    if memchr(base, 13, bytes.count) != nil { return nil }
                    return memmem(base, bytes.count, start, pattern.count) != nil
                } ?? nil
            } ?? nil
        return found ?? haystack.contains(needle)
    }

    nonisolated static func isSubsequence(_ needle: String, of haystack: String, ascii: Bool) -> Bool {
        if ascii {
            var remaining = needle.utf8.makeIterator()
            var next = remaining.next()
            for byte in haystack.utf8 {
                if byte == 13 { return isSubsequence(needle, of: haystack, ascii: false) }
                if byte == next {
                    next = remaining.next()
                    if next == nil { return true }
                }
            }
            return next == nil
        }
        var remaining = needle[...]
        for character in haystack where character == remaining.first {
            remaining = remaining.dropFirst()
            if remaining.isEmpty { return true }
        }
        return remaining.isEmpty
    }

    @concurrent
    private nonisolated static func list(_ directory: String) async -> [String] {
        return enumerate(directory)
    }

    private nonisolated static func enumerate(_ directory: String) -> [String] {
        let root = URL(fileURLWithPath: directory).standardizedFileURL
        let rootComponents = root.pathComponents
        let skipped: Set<String> = ["logs", "cache", "libraries", "versions"]
        let extensions: Set<String> = ["properties", "yml", "yaml", "json", "toml", "txt"]
        guard
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
        else { return [] }
        var results: [String] = []
        while let url = enumerator.nextObject() as? URL {
            let relativeComponents = Array(url.standardizedFileURL.pathComponents.dropFirst(rootComponents.count))
            guard !relativeComponents.isEmpty else { continue }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let directoryName = url.lastPathComponent.lowercased()
                if directoryName.hasPrefix("world") || skipped.contains(directoryName) || relativeComponents.count > 4 {
                    enumerator.skipDescendants()
                }
                continue
            }
            let directoryDepth = relativeComponents.count - 1
            guard directoryDepth <= 4, extensions.contains(url.pathExtension.lowercased()) else { continue }
            results.append(relativeComponents.joined(separator: "/"))
        }
        return results
    }
}

/// The chat box's surface: a high-contrast legible base that prevents the scrolled timeline
/// and blue equalizer activity from bleeding through, with Liquid Glass depth and a hairline edge.
@available(macOS 26, *)
private struct ComposerSurface: ViewModifier {
    @Environment(\.isOnGlassPanel) private var isOnGlassPanel
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let isDark = colorScheme == .dark
        if isOnGlassPanel || performanceMode {
            content
                .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.overlay(isDark ? 0.14 : 0.08), lineWidth: 1)
                }
        } else {
            content
                .assistantGlass(.rounded(22))
                .background {
                    shape
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                        .background(shape.fill(Color(nsColor: .windowBackgroundColor)))
                }
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.overlay(isDark ? 0.14 : 0.08), lineWidth: 1)
                }
        }
    }
}
