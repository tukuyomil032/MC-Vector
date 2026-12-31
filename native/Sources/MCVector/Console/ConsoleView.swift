// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The Console (React ConsoleView): address, status and memory, find with
/// regex, a level filter, saving the log, up to five pinned lines, the log
/// itself, and the command line with history.
struct ConsoleView: View {
    let serverID: String
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(NgrokModel.self) private var ngrok

    @State private var levelFilter: LogLevel?
    @State private var isSearching = false
    @State private var query = ""
    @State private var useRegex = false
    @State private var currentMatch = 0
    @State private var pinnedIDs: [Int] = []
    @State private var isAtBottom = true
    @State private var copied = false
    /// The public ngrok address is the one showing (it takes turns with localhost).
    @State private var showsPublic = false
    @FocusState private var searchFocused: Bool
    /// Bumped to move typing back to the command line.
    @State private var commandFocusRequest = 0
    /// Bumped by "jump to latest" on the command line.
    @State private var jumpRequest = 0
    /// Jumps to the bottom edge: scrollTo(id) misses lazy rows not laid out yet.
    @State private var logPosition = ScrollPosition(idType: Int.self)
    /// Sees to it that a jump ends in following new lines.
    @State private var landing: Task<Void, Never>?

    static let maxPins = ConsoleFilter.maxPins

    private var server: ServerProfile? { app.servers.first { $0.id == serverID } }
    private var status: String { runtime.status(of: serverID) }
    private var entries: [ServerRuntime.Entry] { runtime.logs[serverID] ?? [] }
    private var visibleEntries: [ServerRuntime.Entry] { ConsoleFilter.visible(entries, level: levelFilter) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if isSearching { searchBar.transition(.motionSlide(edge: .top)) }
            if !pinnedEntries.isEmpty { pinnedArea.transition(.motionSlide(edge: .top)) }
            Divider()
            logArea
            Divider()
            // Scrolled up, "jump to latest" tears off the command line's glass
            // and floats above it; back at the bottom it melts in again.
            CommandLine(
                serverID: serverID, isOnline: status == "online", focusRequest: commandFocusRequest,
                showsJump: !isAtBottom && !visibleEntries.isEmpty, jump: { jumpRequest += 1 })
        }
        .background(.background)
        .animation(Motion.standard, value: isSearching)
        .animation(Motion.standard, value: pinnedIDs)
        .animation(Motion.standard, value: levelFilter)
        #if DEBUG
            .onAppear { applyCapturePreset() }
            .onReceive(NotificationCenter.default.publisher(for: .consoleCaptureAction)) { _ in applyCaptureAction() }
        #endif
    }

    #if DEBUG
        /// Capture tooling: opens the Console with a search, filter or pin set.
        struct CapturePreset {
            var query = ""
            var level: LogLevel?
            var pinFirstWarning = false
        }

        static var capturePreset: CapturePreset?

        /// Capture tooling: drives an open Console during MOTION-* recordings.
        enum CaptureAction: Equatable {
            case openSearch(String)
            case closeSearch
            case pinFirstWarning
            /// Scrolls to the first line, so the jump button tears off the field.
            case scrollToTop
            /// Presses the jump button.
            case jumpLatest
        }

        /// Whether the console last thought it stays at the newest line.
        static var captureFollows = true

        static var captureAction: CaptureAction? {
            didSet { NotificationCenter.default.post(name: .consoleCaptureAction, object: nil) }
        }

        private func applyCaptureAction() {
            guard let action = Self.captureAction else { return }
            Self.captureAction = nil
            switch action {
            case .openSearch(let text):
                isSearching = true
                query = text
            case .closeSearch:
                isSearching = false
                query = ""
            case .pinFirstWarning:
                if let warning = entries.first(where: { $0.level != .info }) { pinnedIDs = [warning.id] }
            case .scrollToTop:
                scrollTarget = visibleEntries.first?.id
            case .jumpLatest:
                jumpRequest += 1
            }
        }

        private func applyCapturePreset() {
            guard let preset = Self.capturePreset else { return }
            Self.capturePreset = nil
            levelFilter = preset.level
            if !preset.query.isEmpty {
                isSearching = true
                query = preset.query
            }
            if preset.pinFirstWarning, let warning = entries.first(where: { $0.level != .info }) {
                pinnedIDs = [warning.id]
            }
        }
    #endif

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button {
                copyAddress()
            } label: {
                Label(
                    copied ? L10n.t("console.status.copied") : address,
                    systemImage: showsPublic && publicAddress != nil ? "globe" : "network"
                )
                .monospacedDigit()
                .contentTransition(.opacity)
            }
            .buttonStyle(.borderless)
            .help(L10n.t("console.status.clickToCopy"))
            .task(id: publicAddress) { await alternateAddress() }

            Label {
                Text(L10n.t(ServerStatusStyle.labelKey(status)))
            } icon: {
                Image(systemName: "circle.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(ServerStatusStyle.color(status))
            }
            .foregroundStyle(.secondary)

            if status == "online", let memory = memoryText {
                LabeledContent(L10n.t("console.status.memory")) {
                    Text(memory)
                        .contentTransition(.numericText())
                        .animation(Motion.value, value: memory)
                }
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            Spacer()

            Button {
                isSearching.toggle()
                searchFocused = isSearching
            } label: {
                Label(L10n.t("console.actions.find"), systemImage: "magnifyingglass")
            }
            .keyboardShortcut("f", modifiers: .command)
            .help(L10n.t("console.actions.find"))
            .glassButtonStyle()

            GlassChoiceButton(
                symbol: "line.3.horizontal.decrease.circle", selection: $levelFilter,
                options: [LogLevel?.none] + LogLevel.allInOrder.map { LogLevel?.some($0) },
                title: { $0?.name ?? L10n.t("console.filter.all") }
            )
            .fixedSize()
            .accessibilityLabel(L10n.t("console.filter.ariaLabel"))

            Button {
                saveLogs()
            } label: {
                Label(L10n.t("console.actions.saveLogs"), systemImage: "square.and.arrow.down")
            }
            .help(L10n.t("console.actions.saveLogs"))
            .glassButtonStyle()
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var address: String {
        ConsoleFilter.shownAddress(port: server?.port, publicAddress: publicAddress, showsPublic: showsPublic)
    }

    /// This server's ngrok address while its tunnel is connected.
    private var publicAddress: String? {
        ngrok.isOn(for: serverID) ? ngrok.shareAddress : nil
    }

    /// Swaps the local and public address every few seconds while there is one.
    private func alternateAddress() async {
        showsPublic = false
        guard publicAddress != nil else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: ConsoleFilter.addressSwap)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.standard) { showsPublic.toggle() }
        }
    }

    private var memoryText: String? {
        ConsoleFilter.memoryText(usedBytes: runtime.memoryBytes[serverID], totalMb: server?.memoryMb)
    }

    private func copyAddress() {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(address, forType: .string) else {
            feedback.toast(.error, L10n.t("console.toast.copyFailed"))
            return
        }
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }

    private func saveLogs() {
        guard !entries.isEmpty else {
            feedback.toast(.info, L10n.t("console.toast.noLogsToSave"))
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(server?.name ?? serverID)-console.log"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ConsoleFilter.savedText(entries).write(to: url, atomically: true, encoding: .utf8)
            feedback.toast(.success, L10n.t("console.toast.logsSaved"))
        } catch {
            feedback.toast(.error, L10n.t("console.toast.logsSaveFailed"))
        }
    }

    // MARK: Search

    private var matcher: Result<(String) -> Bool, Error>? {
        ConsoleFilter.matcher(query: query, regex: useRegex)
    }

    private var matchIDs: [Int] { ConsoleFilter.matchIDs(visibleEntries, matcher: matcher) }

    private var searchBar: some View {
        let matches = matchIDs
        return HStack(spacing: 8) {
            TextField(L10n.t("console.search.label"), text: $query, prompt: Text(L10n.t("console.search.placeholder")))
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassSurface(Capsule(), interactive: true)
                .focused($searchFocused)
                .onSubmit { step(1, in: matches) }
                .onChange(of: query) { currentMatch = 0 }
            if case .failure? = matcher {
                FieldError(L10n.t("console.search.invalidRegex"))
                    .font(.caption)
            } else if !matches.isEmpty {
                Text(L10n.t("console.search.count", ["current": currentMatch + 1, "total": matches.count]))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(currentMatch)))
                    .animation(Motion.value, value: currentMatch)
            }
            // Glass like the rest of the row: blue glass while regex is on.
            Button(L10n.t("console.search.regex")) { useRegex.toggle() }
                .glassButtonStyle(prominent: useRegex)
                .accessibilityAddTraits(useRegex ? .isSelected : [])
                .animation(Motion.snappy, value: useRegex)
            stepButtons(matches)
            Button {
                isSearching = false
                query = ""
            } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold))
            }
            .glassButtonStyle()
            .keyboardShortcut(.cancelAction)
            .help(L10n.t("common.close"))
            .accessibilityLabel(L10n.t("common.close"))
        }
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    /// ↑ and ↓ as one glass capsule split by a hairline, like a two-button
    /// group on the toolbar.
    private func stepButtons(_ matches: [Int]) -> some View {
        let enabled = Self.canStep(matches)
        return HStack(spacing: 0) {
            stepButton("chevron.up", help: "console.search.prev") { step(-1, in: matches) }
            Divider().frame(height: 14)
            stepButton("chevron.down", help: "console.search.next") { step(1, in: matches) }
        }
        .glassSurface(Capsule(), interactive: enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .fixedSize()
    }

    private func stepButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.t(help))
        .accessibilityLabel(L10n.t(help))
    }

    /// ↑ and ↓ step through matches only when there are some.
    nonisolated static func canStep(_ matches: [Int]) -> Bool { !matches.isEmpty }

    @State private var scrollTarget: Int?

    private func step(_ delta: Int, in matches: [Int]) {
        guard !matches.isEmpty else { return }
        currentMatch = ConsoleFilter.step(currentMatch, by: delta, count: matches.count)
        scrollTarget = matches[currentMatch]
    }

    // MARK: Pins

    private var pinnedEntries: [ServerRuntime.Entry] { ConsoleFilter.pinned(entries, ids: pinnedIDs) }

    private func togglePin(_ entry: ServerRuntime.Entry) {
        let result = ConsoleFilter.togglePin(entry.id, in: pinnedIDs)
        if result.refused {
            feedback.toast(.warning, L10n.t("console.toast.pinLimitReached", ["max": Self.maxPins]))
        }
        pinnedIDs = result.ids
    }

    private var pinnedArea: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L10n.t("console.pinned.title"), systemImage: "pin.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(pinnedEntries) { entry in
                LogRow(entry: entry, isPinned: true, isMatch: false) { togglePin(entry) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.4))
    }

}

// MARK: Log

extension ConsoleView {
    /// A line that arrives just as the jump gets to the end can leave the log behind: the scroll
    /// anchor does not hold yet. Then it goes on to the end, unless the reader scrolls.
    private func land() async {
        for _ in 0..<ConsoleFollowing.landingTries {
            try? await Task.sleep(for: ConsoleFollowing.landingPause)
            guard !Task.isCancelled,
                ConsoleFollowing.jumpsAgain(follows: isAtBottom, isPositionedByUser: logPosition.isPositionedByUser)
            else { return }
            logPosition.scrollTo(edge: .bottom)
        }
    }

    private var logArea: some View {
        let visible = visibleEntries
        let currentID = matchIDs.indices.contains(currentMatch) ? matchIDs[currentMatch] : nil
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { entry in
                        LogRow(entry: entry, isPinned: pinnedIDs.contains(entry.id), isMatch: entry.id == currentID) {
                            togglePin(entry)
                        }
                        .id(entry.id)
                        .transition(.motionRise)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                // New lines rise in; bursts stay cheap because only the tail changes.
                .animation(Motion.standard, value: visible.last?.id)
                .animation(Motion.snappy, value: currentID)
            }
            // Lines start at the top while they fit; once they overflow, the view
            // opens at the newest line and stays there as lines arrive.
            // A click on the log (not a drag that selects text) sends typing back to
            // the command line; selectable log text would otherwise keep the focus.
            .scrollPosition($logPosition)
            .simultaneousGesture(TapGesture().onEnded { commandFocusRequest += 1 })
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            // This alone follows new lines. Scrolling to the end as well, in the update that adds a
            // line, made SwiftUI lay the log out forever once it overflowed by a few points
            // (VERIFY-console-follow).
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollGeometryChange(for: ConsoleFollowing.Place.self) { geometry in
                .init(
                    contentHeight: geometry.contentSize.height, top: geometry.visibleRect.minY,
                    bottom: geometry.visibleRect.maxY)
            } action: { old, new in
                let follows = ConsoleFollowing.follows(isAtBottom, from: old, to: new)
                if follows != isAtBottom { isAtBottom = follows }
                #if DEBUG
                    Self.captureFollows = follows
                #endif
            }
            .onChange(of: scrollTarget) { _, target in
                if let target { withAnimation { proxy.scrollTo(target, anchor: .center) } }
            }
            .overlay {
                if visible.isEmpty {
                    Text(
                        levelFilter.map { L10n.t("console.emptyLog.notFound", ["level": $0.name]) }
                            ?? L10n.t("console.emptyLog.waiting")
                    )
                    .foregroundStyle(.secondary)
                }
            }
            .onChange(of: jumpRequest) {
                withAnimation { logPosition.scrollTo(edge: .bottom) }
                landing?.cancel()
                landing = Task { await land() }
            }
            .onDisappear { landing?.cancel() }
        }
    }
}

/// One console line: monospaced text colored by level, with a pin button on hover.
private struct LogRow: View {
    let entry: ServerRuntime.Entry
    let isPinned: Bool
    let isMatch: Bool
    let togglePin: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(entry.text)
                .font(.system(.callout, design: .monospaced))
                .fontWeight(entry.level == .info ? .regular : .semibold)
                .foregroundStyle(entry.level.color)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: togglePin) {
                Image(systemName: isPinned ? "pin.slash" : "pin")
            }
            .buttonStyle(.borderless)
            .opacity(isHovered || isPinned ? 1 : 0)
            .help(L10n.t(isPinned ? "console.pinned.unpin" : "console.pinned.pin"))
        }
        .padding(.vertical, 1)
        .padding(.leading, entry.level == .info ? 0 : 4)
        .overlay(alignment: .leading) {
            // React marks warnings and errors with a left border.
            if entry.level != .info {
                Rectangle().fill(entry.level.color).frame(width: 2)
            }
        }
        .background(isMatch ? Color.accentColor.opacity(0.25) : .clear)
        .onHover { isHovered = $0 }
    }
}

/// `>` prompt, input and Send, with ↑/↓ history (100 entries per server).
private struct CommandLine: View {
    let serverID: String
    let isOnline: Bool
    let focusRequest: Int
    /// Scrolled up: "jump to latest" floats above the field.
    var showsJump = false
    var jump: () -> Void = {}
    @Environment(ServerRuntime.self) private var runtime
    @FocusState private var isFocused: Bool
    @Environment(FeedbackCenter.self) private var feedback
    @State private var text = ""
    @State private var history = CommandHistory()
    @State private var isSending = false

    private var historyKey: String { "console-history:\(serverID)" }

    var body: some View {
        GlassTearOff(isTorn: showsJump, isSwollen: isFocused && isOnline) {
            field
        } piece: {
            Button(action: jump) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("console.actions.jumpLatest"))
            .accessibilityLabel(L10n.t("console.actions.jumpLatest"))
        }
        // GlassKit's own melt (the metaball mask), picked in the Playground.
        .environment(\.glassMeltStyle, .custom)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear {
            history = CommandHistory(items: UserDefaults.standard.stringArray(forKey: historyKey) ?? [])
            if isOnline { isFocused = true }
        }
        .onChange(of: focusRequest) { if isOnline { isFocused = true } }
        .onChange(of: isOnline) { _, online in if online { isFocused = true } }
    }

    /// `>`, the input and Send, without glass (GlassTearOff draws it).
    private var field: some View {
        HStack(spacing: 8) {
            Text(">")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
            TextField(
                L10n.t("console.command.label"), text: $text,
                prompt: Text(L10n.t(isOnline ? "console.command.placeholder" : "console.command.offlineHint"))
            )
            .textFieldStyle(.plain)
            .font(.system(.body, design: .monospaced))
            .focused($isFocused)
            .onSubmit { Task { await send() } }
            .onKeyPress(.upArrow) {
                recall(-1)
                return .handled
            }
            .onKeyPress(.downArrow) {
                recall(1)
                return .handled
            }
            Button(L10n.t("console.actions.send")) { Task { await send() } }
                .glassButtonStyle(prominent: true)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || isSending)
        }
        .disabled(!isOnline)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    private func send() async {
        let command = text.trimmingCharacters(in: .whitespaces)
        guard isOnline, !command.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do throws(CoreError) {
            try await runtime.send(command, to: serverID)
        } catch {
            // Unlike React, the input stays so the command can be fixed or resent.
            feedback.showError(L10n.t("native.console.sendFailed"), message: error.uiText)
            return
        }
        history.record(command)
        UserDefaults.standard.set(history.items, forKey: historyKey)
        text = ""
    }

    /// ↑ goes back in history, ↓ forward; the unsent draft comes back at the end.
    private func recall(_ delta: Int) {
        if let recalled = history.recall(delta, text: text) { text = recalled }
    }
}

extension LogLevel {
    static let allInOrder: [LogLevel] = [.info, .warn, .error, .fatal]

    /// React shows the level names as they are.
    var name: String {
        switch self {
        case .info: "INFO"
        case .warn: "WARN"
        case .error: "ERROR"
        case .fatal: "FATAL"
        }
    }

    var color: Color {
        switch self {
        case .info: .secondary
        case .warn: .orange
        case .error, .fatal: .red
        }
    }
}

#if DEBUG
    extension Notification.Name {
        static let consoleCaptureAction = Notification.Name("mcvector.console.captureAction")
    }
#endif
