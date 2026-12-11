import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localize proposed server change previews; replace Git inspection with proposed server changes. Not the original Droppy Code.
import AppKit
import SwiftUI

@available(macOS 26, *)
struct DiffInspector: View {
    let runtime: ThreadRuntime
    var onClose: @MainActor () -> Void = {}

    @State private var collapsed: Set<String> = []

    private var changes: [ProposedChange] { runtime.proposedChanges }

    var body: some View {
        VStack(spacing: 0) {
            AssistantGlassGroup(spacing: 2) {
                HStack(spacing: 10) {
                    Text(verbatim: t("native.assistant.diff.proposedChanges", "Proposed changes"))
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(Chrome.primaryText)
                    Spacer(minLength: 8)
                    if !changes.isEmpty {
                        Text(
                            verbatim: changes.count == 1
                                ? t("native.assistant.diff.fileCount.one", "1 file")
                                : t(
                                    "native.assistant.diff.fileCount.other", "{count} files",
                                    ["count": String(changes.count)])
                        )
                        .font(.system(.subheadline))
                        .foregroundStyle(Chrome.secondaryText)
                    }
                    ChromeCapsule {
                        ChromeIconButton(
                            symbol: "xmark",
                            help: t("native.assistant.diff.closeProposedChanges", "Close proposed changes"),
                            action: onClose)
                    }
                }
            }
            .padding(.horizontal, Chrome.chromeHorizontalPadding)
            .padding(.top, Chrome.chromeTopPadding)
            .padding(.bottom, 10)

            if changes.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text(verbatim: t("native.assistant.diff.noProposedChanges", "No proposed changes"))
                    } icon: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                } description: {
                    Text(
                        verbatim: t(
                            "native.assistant.diff.pendingApprovalPreviewsDescription",
                            "Server file previews from pending approvals appear here."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(changes.enumerated()), id: \.element.id) { index, change in
                            let isCollapsed = collapsed.contains(change.id)
                            ProposedChangeCard(change: change, isCollapsed: isCollapsed) {
                                if isCollapsed {
                                    collapsed.remove(change.id)
                                } else {
                                    collapsed.insert(change.id)
                                }
                            }
                            .id(change.id)
                            .accessibilitySortPriority(Double(changes.count - index))
                        }
                    }
                    .padding(12)
                }
                .scrollIndicators(.automatic)
            }
        }
        .onChange(of: changes.map(\.id)) { _, ids in
            collapsed.formIntersection(Set(ids))
        }
    }
}

@available(macOS 26, *)
struct ProposedChangeCard: View {
    let change: ProposedChange
    let isCollapsed: Bool
    let toggle: () -> Void

    @State private var showsAllLines = false
    private let lines: [UnifiedChangeLine]
    /// Unchanged lines kept around each change; nil shows the whole file. An approval card
    /// passes a few, so a one-line edit to a long file stays a short card.
    private let contextLines: Int?

    init(change: ProposedChange, isCollapsed: Bool, contextLines: Int? = nil, toggle: @escaping () -> Void) {
        self.change = change
        self.isCollapsed = isCollapsed
        self.contextLines = contextLines
        self.toggle = toggle
        self.lines = unifiedLines(before: change.before, after: change.after)
    }

    /// One row of the trimmed diff: a line, or a gap standing for the unchanged lines between hunks.
    private enum TrimmedRow: Identifiable {
        case line(UnifiedChangeLine)
        case gap(id: Int, count: Int)

        var id: Int {
            switch self {
            case .line(let line): line.id
            case .gap(let id, _): -1 - id
            }
        }
    }

    /// The changed lines with `context` unchanged lines around each, and a gap for the rest.
    private static func trimmed(_ lines: [UnifiedChangeLine], context: Int) -> [TrimmedRow] {
        let changed = lines.indices.filter { lines[$0].kind != .context }
        guard !changed.isEmpty else { return lines.map(TrimmedRow.line) }
        var keep = Set<Int>()
        for index in changed {
            keep.formUnion(max(0, index - context)...min(lines.count - 1, index + context))
        }
        var rows: [TrimmedRow] = []
        var skipped = 0
        for index in lines.indices {
            if keep.contains(index) {
                if skipped > 0 {
                    rows.append(.gap(id: index, count: skipped))
                    skipped = 0
                }
                rows.append(.line(lines[index]))
            } else {
                skipped += 1
            }
        }
        if skipped > 0 { rows.append(.gap(id: lines.count, count: skipped)) }
        return rows
    }

    private var additions: Int { lines.filter { $0.kind == .addition }.count }
    private var deletions: Int { lines.filter { $0.kind == .deletion }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Chrome.secondaryText)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    Image(systemName: "doc.text")
                        .foregroundStyle(Chrome.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            verbatim: change.path.isEmpty
                                ? t("native.assistant.diff.untitledFile", "Untitled file") : change.path
                        )
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.head)
                        if !change.summary.isEmpty {
                            Text(verbatim: change.summary)
                                .font(.caption)
                                .foregroundStyle(Chrome.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 8)
                    DiffStatLabel(additions: additions, deletions: deletions)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                if lines.isEmpty {
                    Text(verbatim: t("native.assistant.diff.noTextDifferences", "No text differences in this preview"))
                        .font(.caption)
                        .foregroundStyle(Chrome.secondaryText)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                } else {
                    lineRows
                        .padding(.bottom, 6)
                }
            }
        }
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var lineRows: some View {
        if let contextLines, !showsAllLines {
            trimmedRows(context: contextLines)
        } else {
            fullRows
        }
    }

    private func trimmedRows(context: Int) -> some View {
        let rows = Self.trimmed(lines, context: context)
        let shown = rows.compactMap { if case .line(let line) = $0 { line } else { nil } }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                switch row {
                case .line(let line):
                    UnifiedChangeLineRow(
                        line: line,
                        rounding: Self.rounding(for: line, at: shown.firstIndex { $0.id == line.id } ?? 0, in: shown)
                    )
                case .gap(_, let count):
                    Text(
                        verbatim: count == 1
                            ? t("native.assistant.diff.unchangedLineCount.one", "⋯ 1 unchanged line")
                            : t(
                                "native.assistant.diff.unchangedLineCount.other", "⋯ {count} unchanged lines",
                                ["count": String(count)])
                    )
                    .font(.caption)
                    .foregroundStyle(Chrome.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }
            }
            if shown.count < lines.count {
                Button {
                    withAnimation(.snappy(duration: 0.3)) { showsAllLines = true }
                } label: {
                    Text(verbatim: t("native.assistant.diff.showWholeFile", "Show whole file"))
                        .font(.caption)
                        .foregroundStyle(Chrome.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary.opacity(0.5), in: Capsule(style: .continuous))
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .font(.system(size: 11.5, design: .monospaced))
        .textSelection(.enabled)
    }

    @ViewBuilder
    private var fullRows: some View {
        let visible = showsAllLines ? lines : Array(lines.prefix(Self.collapsedLineLimit))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, line in
                UnifiedChangeLineRow(
                    line: line,
                    rounding: Self.rounding(for: line, at: index, in: visible)
                )
            }
            if !showsAllLines, lines.count > Self.collapsedLineLimit {
                Button {
                    showsAllLines = true
                } label: {
                    Text(
                        verbatim: t(
                            "native.assistant.diff.showAllLines", "Show all {count} lines",
                            ["count": String(lines.count)])
                    )
                    .font(.caption)
                    .foregroundStyle(Chrome.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.5), in: Capsule(style: .continuous))
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .font(.system(size: 11.5, design: .monospaced))
        .textSelection(.enabled)
    }

    private static let collapsedLineLimit = 200

    private static func rounding(for line: UnifiedChangeLine, at index: Int, in lines: [UnifiedChangeLine])
        -> UnevenRoundedRectangle
    {
        let radius: CGFloat = 8
        let top = line.kind != .context && (index == 0 || lines[index - 1].kind != line.kind)
        let bottom = line.kind != .context && (index == lines.count - 1 || lines[index + 1].kind != line.kind)
        return UnevenRoundedRectangle(
            topLeadingRadius: top ? radius : 0,
            bottomLeadingRadius: bottom ? radius : 0,
            bottomTrailingRadius: bottom ? radius : 0,
            topTrailingRadius: top ? radius : 0,
            style: .continuous
        )
    }
}

@available(macOS 26, *)
private struct UnifiedChangeLine: Identifiable {
    enum Kind: Equatable { case context, deletion, addition }

    let id: Int
    let kind: Kind
    let oldNumber: Int?
    let newNumber: Int?
    let text: String
}

@available(macOS 26, *)
private func unifiedLines(before: String, after: String) -> [UnifiedChangeLine] {
    let oldLines = sourceLines(before)
    let newLines = sourceLines(after)
    let rows = oldLines.count + 1
    let columns = newLines.count + 1
    let maxCells = 500_000

    guard rows <= maxCells / max(columns, 1) else {
        return oldLines.enumerated().map {
            UnifiedChangeLine(
                id: $0.offset, kind: .deletion, oldNumber: $0.offset + 1, newNumber: nil, text: $0.element)
        }
            + newLines.enumerated().map {
                UnifiedChangeLine(
                    id: oldLines.count + $0.offset, kind: .addition, oldNumber: nil, newNumber: $0.offset + 1,
                    text: $0.element)
            }
    }

    var common = Array(repeating: 0, count: rows * columns)
    if !oldLines.isEmpty, !newLines.isEmpty {
        for oldIndex in (0..<oldLines.count).reversed() {
            for newIndex in (0..<newLines.count).reversed() {
                let cell = oldIndex * columns + newIndex
                if oldLines[oldIndex] == newLines[newIndex] {
                    common[cell] = common[(oldIndex + 1) * columns + newIndex + 1] + 1
                } else {
                    common[cell] = max(
                        common[(oldIndex + 1) * columns + newIndex], common[oldIndex * columns + newIndex + 1])
                }
            }
        }
    }

    var result: [UnifiedChangeLine] = []
    var oldIndex = 0
    var newIndex = 0
    var oldNumber = 1
    var newNumber = 1
    while oldIndex < oldLines.count || newIndex < newLines.count {
        if oldIndex < oldLines.count, newIndex < newLines.count, oldLines[oldIndex] == newLines[newIndex] {
            result.append(
                UnifiedChangeLine(
                    id: result.count, kind: .context, oldNumber: oldNumber, newNumber: newNumber,
                    text: oldLines[oldIndex]))
            oldIndex += 1
            newIndex += 1
            oldNumber += 1
            newNumber += 1
        } else if oldIndex < oldLines.count,
            newIndex == newLines.count
                || common[(oldIndex + 1) * columns + newIndex] >= common[oldIndex * columns + newIndex + 1]
        {
            result.append(
                UnifiedChangeLine(
                    id: result.count, kind: .deletion, oldNumber: oldNumber, newNumber: nil, text: oldLines[oldIndex]))
            oldIndex += 1
            oldNumber += 1
        } else if newIndex < newLines.count {
            result.append(
                UnifiedChangeLine(
                    id: result.count, kind: .addition, oldNumber: nil, newNumber: newNumber, text: newLines[newIndex]))
            newIndex += 1
            newNumber += 1
        }
    }
    return result
}

@available(macOS 26, *)
private func sourceLines(_ source: String) -> [String] {
    guard !source.isEmpty else { return [] }
    var lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    if source.hasSuffix("\n") { lines.removeLast() }
    return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
}

@available(macOS 26, *)
private struct UnifiedChangeLineRow: View {
    let line: UnifiedChangeLine
    let rounding: UnevenRoundedRectangle

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: line.oldNumber.map(String.init) ?? "")
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(Chrome.secondaryText)
            Text(verbatim: line.newNumber.map(String.init) ?? "")
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(Chrome.secondaryText)
            Text(verbatim: marker)
                .frame(width: 16, alignment: .center)
                .foregroundStyle(markerColor)
            Text(verbatim: line.text.isEmpty ? " " : line.text)
                .foregroundStyle(line.kind == .context ? Chrome.primaryText : markerColor)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: rounding)
    }

    private var marker: String {
        switch line.kind {
        case .context: " "
        case .deletion: "−"
        case .addition: "+"
        }
    }

    private var markerColor: Color {
        switch line.kind {
        case .context: Chrome.secondaryText
        case .deletion: .red
        case .addition: .green
        }
    }

    private var background: Color {
        switch line.kind {
        case .context: .clear
        case .deletion: .red.opacity(0.12)
        case .addition: .green.opacity(0.12)
        }
    }
}

/// A transient, wide preview popover. The coordinator owns visibility locally so the runtime
/// remains a source of proposed server changes rather than UI state for a removed Git diff.
@available(macOS 26, *)
@MainActor
final class DiffPopoverCoordinator: NSObject, NSPopoverDelegate {
    static let width: CGFloat = 640
    static let height: CGFloat = 540

    private let popover = NSPopover()
    private weak var anchor: NSView?
    private weak var fallback: NSView?
    private var runtime: ThreadRuntime?
    private var desiredVisible = false
    private var monitors: [Any] = []
    private var onDismiss: @MainActor () -> Void = {}

    override init() {
        super.init()
        popover.behavior = .semitransient
        popover.animates = true
        popover.delegate = self
    }

    func setAnchor(_ view: NSView) {
        anchor = view
        if desiredVisible { show() }
    }

    func setFallbackAnchor(_ view: NSView) {
        fallback = view
        if desiredVisible { show() }
    }

    func sync(isVisible: Bool, runtime: ThreadRuntime, onDismiss: @escaping @MainActor () -> Void = {}) {
        if let current = self.runtime, current !== runtime {
            close()
        }
        self.runtime = runtime
        self.onDismiss = onDismiss
        desiredVisible = isVisible
        if isVisible { show() } else { close() }
    }

    func reopen(runtime: ThreadRuntime) {
        guard self.runtime === runtime else { return }
        desiredVisible = true
        show()
    }

    func close() {
        stopMonitors()
        desiredVisible = false
        if popover.isShown { popover.performClose(nil) }
    }

    private func resolvedAnchor() -> (view: NSView, edge: NSRectEdge)? {
        guard let view = [anchor, fallback].compactMap({ $0 }).first(where: { $0.window != nil }) else { return nil }
        return (view, .maxY)
    }

    private func show() {
        guard desiredVisible, let runtime, let target = resolvedAnchor() else { return }
        guard !popover.isShown else { return }
        popover.setFixedContent(
            DiffInspector(runtime: runtime, onClose: { [weak self] in self?.close() }),
            size: NSSize(width: Self.width, height: Self.height)
        )
        startMonitors()
        popover.show(relativeTo: target.view.bounds, of: target.view, preferredEdge: target.edge)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.stopMonitors()
            self.desiredVisible = false
            self.popover.contentViewController = nil
            self.onDismiss()
        }
    }

    private func handleMouseDown(_ event: NSEvent) -> NSEvent? {
        if event.window === popover.contentViewController?.view.window { return event }
        close()
        return event
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard event.keyCode == 53 else { return event }
        close()
        return nil
    }

    private func startMonitors() {
        guard monitors.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
            handler: { [weak self] event in
                self?.handleMouseDown(event) ?? event
            })
        {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown,
            handler: { [weak self] event in
                self?.handleKeyDown(event) ?? event
            })
        {
            monitors.append(monitor)
        }
    }

    private func stopMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }
}
