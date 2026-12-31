// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The text editor inside the Files view (React FileEditorWorkspace): a header
/// with Close, the file name, the unsaved dot and Save (⌘S); the text; and a
/// status bar with the language, encoding, line endings, cursor position and
/// save state.
struct FileEditorView: View {
    let close: () -> Void
    /// The line to show once loaded.
    private let startLine: Int?

    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(\.colorScheme) private var colorScheme
    private let editorSettings = EditorSettings.shared
    @State private var document: EditorDocument

    init(
        serverID: String, file: OpenedFile, software: String? = nil, version: String? = nil,
        close: @escaping () -> Void
    ) {
        self.close = close
        startLine = file.line
        _document = State(
            initialValue: EditorDocument(
                serverID: serverID, relativePath: file.relative, fileName: file.name, size: file.size,
                software: software, version: version
            ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                // On a part of its own: a view shows only one of its alerts.
                .alert(
                    L10n.t("native.files.editor.changedOnDiskTitle"),
                    isPresented: Binding(get: { document.isAskingAboutConflict }, set: { _ in })
                ) {
                    Button(L10n.t("native.files.editor.reload")) { document.answerConflict(.reload) }
                    Button(L10n.t("native.files.editor.overwrite"), role: .destructive) {
                        document.answerConflict(.overwrite)
                    }
                    Button(L10n.t("common.cancel"), role: .cancel) { document.answerConflict(.cancel) }
                } message: {
                    Text(L10n.t("native.files.editor.changedOnDiskDescription", ["name": document.fileName]))
                }
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            statusBar
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(document.fileName)
        .focusedSceneValue(\.isEditorActive, document.isEditable)
        .task {
            await document.load()
            if let startLine { document.goTo(line: startLine) }
            #if DEBUG
                await runCaptureScript()
            #endif
        }
        .onChange(of: document.isGoToLineRequested) { _, requested in
            guard requested else { return }
            document.isGoToLineRequested = false
            Task { await promptGoToLine() }
        }
        .onChange(of: document.isDirty) { _, dirty in app.hasUnsavedEditor = dirty }
        .onChange(of: document.isSaving) { _, saving in app.isEditorSaving = saving }
        // The assistant may have written to the open file.
        .onChange(of: app.filesRevision[document.serverID]) { Task { await document.reloadIfUnedited() } }
        .onDisappear {
            document.answerConflict(.cancel)
            app.hasUnsavedEditor = false
            app.isEditorSaving = false
        }
        .alert(
            L10n.t("files.confirm.discardChangesTitle"),
            isPresented: Binding(
                get: { app.pendingLeave != nil },
                set: { if !$0 { app.pendingLeave = nil } }
            ),
            presenting: app.pendingLeave
        ) { leave in
            Button(L10n.t("common.save")) {
                Task {
                    if await document.save(feedback: feedback) { finish(leave) }
                }
            }
            .keyboardShortcut(.defaultAction)
            Button(L10n.t("files.confirm.discardButton"), role: .destructive) { finish(leave) }
            Button(L10n.t("common.cancel"), role: .cancel) { app.pendingLeave = nil }
        } message: { leave in
            Text(L10n.t(leave == .closeEditor ? "files.confirm.discardChanges" : "unsavedChanges.description"))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                requestClose()
            } label: {
                Label(L10n.t("files.editor.close"), systemImage: "chevron.left")
            }
            .labelStyle(.iconOnly)
            .glassButtonStyle()
            .help(L10n.t("files.editor.close"))
            .disabled(document.isSaving)

            FileIconView(name: document.fileName, isDirectory: false, icons: MinecraftIcons.resolver)
            Text(document.fileName)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(document.relativePath)
            if document.isDirty {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 7, height: 7)
                    .help(L10n.t("files.editor.unsaved"))
                    .accessibilityLabel(Text(L10n.t("files.editor.unsaved")))
                    .transition(.motionPop)
            }

            Spacer(minLength: 8)

            Button {
                Task { await document.save(feedback: feedback) }
            } label: {
                HStack(spacing: 6) {
                    if document.isSaving {
                        ProgressView().controlSize(.mini)
                            .transition(.motionFade)
                    }
                    Text(L10n.t(document.isSaving ? "files.editor.saving" : "common.save"))
                        .contentTransition(.interpolate)
                }
            }
            .glassButtonStyle(prominent: true)
            .keyboardShortcut("s", modifiers: .command)
            .help(L10n.t("files.editor.saveShortcut", ["shortcut": "⌘S"]))
            .disabled(!document.isEditable || !document.isDirty || document.isSaving)
        }
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .animation(Motion.snappy, value: document.isDirty)
        .animation(Motion.snappy, value: document.isSaving)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        ZStack {
            switch document.phase {
            case .loading:
                ProgressView(L10n.t("files.loading"))
                    .transition(.motionFade)
            case .unsupported(let reason):
                ContentUnavailableView {
                    Label(L10n.t("files.editor.unsupportedTitle"), systemImage: "doc.questionmark")
                } description: {
                    Text(reason)
                }
                .transition(.motionFade)
            case .failed(let error):
                ContentUnavailableView {
                    Label(L10n.t("files.toast.readFailed"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error.uiText)
                } actions: {
                    Button(L10n.t("properties.retry")) { Task { await document.load() } }
                        .glassButtonStyle()
                }
                .transition(.motionFade)
            case .ready:
                // No SwiftUI animation reaches the AppKit text view itself.
                CodeTextView(
                    document: document,
                    style: .init(
                        themeID: editorSettings.themeID,
                        isDark: colorScheme == .dark,
                        fontSize: editorSettings.fontSize,
                        wrapLines: editorSettings.wrapLines,
                        showInvisibles: editorSettings.showInvisibles
                    )
                )
                .transition(.motionFade)
            }
        }
        .animation(Motion.standard, value: document.phase)
    }

    // MARK: Status bar

    private var statusBar: some View {
        HStack(spacing: 14) {
            Text(document.language.displayName)
            if document.isEditable {
                Text(document.hasBOM ? L10n.t("native.files.editor.utf8Bom") : L10n.t("files.editor.encoding"))
                HStack(spacing: 4) {
                    Text(document.lineEnding == .crlf ? "CRLF" : "LF")
                    if document.mixedLineEndings {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(
                                L10n.t(
                                    "native.files.editor.mixedLineEndings",
                                    [
                                        "ending": document.lineEnding == .crlf ? "CRLF" : "LF"
                                    ])
                            )
                            .accessibilityLabel(
                                Text(
                                    L10n.t(
                                        "native.files.editor.mixedLineEndings",
                                        [
                                            "ending": document.lineEnding == .crlf ? "CRLF" : "LF"
                                        ])))
                    }
                }
                Text(L10n.t("files.editor.lineColumn", ["line": document.line, "column": document.column]))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(Motion.snappy, value: document.line)
                    .animation(Motion.snappy, value: document.column)
            }
            Spacer()
            if !document.diagnostics.isEmpty {
                Label("\(document.diagnostics.count)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .contentTransition(.numericText())
                    .help(L10n.t("native.editor.diagnostic.count", ["count": document.diagnostics.count]))
                    .transition(.motionFade)
            }
            saveState
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .animation(Motion.snappy, value: document.diagnostics.count)
        .accessibilityElement(children: .combine)
    }

    private var saveState: some View {
        Group {
            if !document.isEditable {
                Label(L10n.t("files.editor.readOnly"), systemImage: "lock")
            } else if document.isSaving {
                Label(L10n.t("files.editor.saving"), systemImage: "arrow.triangle.2.circlepath")
            } else if document.isDirty {
                Label(L10n.t("files.editor.unsaved"), systemImage: "circle.fill")
                    .foregroundStyle(Color.accentColor)
            } else {
                Label(L10n.t("files.editor.saved"), systemImage: "checkmark")
            }
        }
        .contentTransition(.symbolEffect(.replace))
        .animation(Motion.snappy, value: document.isDirty)
        .animation(Motion.snappy, value: document.isSaving)
    }

    // MARK: Go to line

    private func promptGoToLine() async {
        guard
            let text = await feedback.prompt(
                title: L10n.t("native.editor.goToLine.title"),
                label: L10n.t("native.editor.goToLine.label"),
                defaultValue: String(document.line),
                confirmLabel: L10n.t("native.editor.goToLine.confirm"),
                validate: { Self.lineNumber($0) == nil ? L10n.t("native.editor.goToLine.invalid") : nil }
            ), let line = Self.lineNumber(text)
        else { return }
        document.goTo(line: line)
    }

    /// A line number from 1, spaces around it allowed.
    nonisolated static func lineNumber(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 1 ? $0 : nil }
    }

    // MARK: Leaving

    private func requestClose() {
        switch Self.closeAction(isSaving: document.isSaving, isDirty: document.isDirty) {
        case .wait: break
        case .ask: app.pendingLeave = .closeEditor
        case .close: close()
        }
    }

    enum CloseAction: Equatable { case wait, ask, close }

    /// A save in flight finishes first; unsaved changes ask; otherwise close.
    nonisolated static func closeAction(isSaving: Bool, isDirty: Bool) -> CloseAction {
        isSaving ? .wait : isDirty ? .ask : .close
    }

    #if DEBUG
        /// Capture tooling: what to do once the file has loaded.
        struct CaptureScript {
            var type: String?
            var save = false
            var confirmClose = false
            /// Opens the suggestion list after typing.
            var showSuggestions = false
            /// Shows the hover card for the first occurrence of this text.
            var hover: String?
            /// Opens the suggestion list after the hover card is up.
            var suggestAfterHover = false
        }

        static var captureScript: CaptureScript?

        private func runCaptureScript() async {
            // Opening can make a second editor that is dropped at once; its task still gets here.
            guard !Task.isCancelled, let script = Self.captureScript, document.isEditable else { return }
            Self.captureScript = nil
            try? await Task.sleep(for: .milliseconds(900))
            if let text = script.type { await document.typeForCapture(text) }
            try? await Task.sleep(for: .milliseconds(500))
            if script.showSuggestions { EditorAssistController.current?.textViewForCapture?.complete(nil) }
            if let hover = script.hover { EditorAssistController.current?.showHoverForCapture(on: hover) }
            if script.suggestAfterHover {
                try? await Task.sleep(for: .milliseconds(1500))
                EditorAssistController.current?.textViewForCapture?.complete(nil)
            }
            if script.save { await document.save(feedback: feedback) }
            if script.confirmClose { requestClose() }
        }
    #endif

    private func finish(_ leave: AppState.PendingLeave) {
        app.hasUnsavedEditor = false
        app.pendingLeave = nil
        // The edits are saved or given up. The window can still stay open (a running server
        // asks before quitting), and the editor would then show them as if they were kept.
        if leave == .closeEditor || leave == .closeWindow { close() }
        if leave != .closeEditor { app.performLeave(leave) }
    }
}

/// The file the editor shows, with the size from the listing (FILE-001 checks
/// it before anything is read).
struct OpenedFile: Equatable {
    let relative: String
    let name: String
    let size: UInt64
    /// The line to show once loaded (Check Format's problem list).
    var line: Int?

    /// NBT files open in the read-only tag tree; everything else in the editor.
    var isNbt: Bool { FileKind.isNbt(name) }
}
