// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import FilesKit
import MCVectorCore
import MCVectorEditorKit
import STTextView

/// One file open in the editor: loading (FILE-001, FILE-003), the unsaved state,
/// the cursor position for the status bar (FILE-006) and saving (FILE-004).
/// The text itself lives in the STTextView; this object reads it from there
/// without copying, so a 5 MiB file is not duplicated on every keystroke.
@MainActor
@Observable
final class EditorDocument {
    /// Files above 5 MiB are not read at all (FILE-001); exactly 5 MiB opens.
    static let maxEditableBytes: UInt64 = 5 * 1024 * 1024

    enum Phase: Equatable {
        case loading
        /// Not editable; the reason is shown and nothing was read or will be saved.
        case unsupported(String)
        case failed(CoreError)
        case ready
    }

    let serverID: String
    let relativePath: String
    let fileName: String
    let size: UInt64
    let language: EditorLanguage
    /// Set for config formats the editor understands (completion, validation).
    let format: ConfigFormat?
    /// The documented settings of this file for the server's software and version.
    let schema: ConfigSchema?
    let entries: [SchemaEntry]

    private(set) var phase: Phase = .loading
    private(set) var isDirty = false
    private(set) var isSaving = false
    private(set) var line = 1
    private(set) var column = 1
    private(set) var hasBOM = false
    private(set) var lineEnding: LineEnding = .lf
    private(set) var mixedLineEndings = false
    /// Validation problems, refreshed shortly after each edit.
    var diagnostics: [Diagnostic] = []
    /// The file changed on disk since it was read, and saving would replace that: the
    /// editor asks. `answerConflict` clears it.
    private(set) var isAskingAboutConflict = false
    @ObservationIgnored private var conflictAnswer: CheckedContinuation<ConflictAnswer, Never>?

    enum ConflictAnswer { case overwrite, reload, cancel }

    /// ⌘L asked for the Go to Line prompt.
    var isGoToLineRequested = false

    /// The text the view starts with.
    @ObservationIgnored private(set) var initialText = ""
    /// The text as last saved (or loaded), compared with the view's text.
    @ObservationIgnored private var baseline: NSString = ""
    @ObservationIgnored private weak var textView: STTextView?
    /// Last computed cursor line, so moving the cursor counts only the lines in between.
    @ObservationIgnored private var lineCache: (location: Int, line: Int, lineStart: Int)?

    init(
        serverID: String, relativePath: String, fileName: String, size: UInt64,
        software: String? = nil, version: String? = nil
    ) {
        self.serverID = serverID
        self.relativePath = relativePath
        self.fileName = fileName
        self.size = size
        language = EditorLanguage.detect(fileName: fileName)
        format = language.format
        let schema = software.flatMap { software in
            ConfigSchemas.store?.schema(
                forRelativePath: relativePath, software: ServerSoftware.id(for: software), version: version
            )
        }
        self.schema = schema
        entries = schema.flatMap { ConfigSchemas.store?.entries(of: $0, version: version) } ?? []
    }

    var isEditable: Bool { phase == .ready }

    // MARK: Loading

    func load() async {
        if FileKind.isBinary(fileName) {
            phase = .unsupported(L10n.t("files.editor.binaryDescription"))
            return
        }
        if size > Self.maxEditableBytes {
            phase = .unsupported(L10n.t("files.editor.largeDescription", ["megabytes": 5]))
            return
        }
        phase = .loading
        do throws(CoreError) {
            let document = try await CoreClient.readTextDocument(serverID: serverID, relative: relativePath)
            // The listing's size can be stale (the file grew since); the core
            // only refuses past its own 16 MiB, so check what was read.
            guard UInt64(document.text.utf8.count) <= Self.maxEditableBytes else {
                phase = .unsupported(L10n.t("files.editor.largeDescription", ["megabytes": 5]))
                return
            }
            hasBOM = document.hasBom
            lineEnding = document.lineEnding
            mixedLineEndings = document.mixedLineEndings
            initialText = document.text
            baseline = document.text as NSString
            isDirty = false
            phase = .ready
        } catch  where error.code == "files.not_text" {
            phase = .unsupported(L10n.t("native.files.editor.notUtf8"))
        } catch  where error.code == "files.too_large" {
            phase = .unsupported(L10n.t("files.editor.largeDescription", ["megabytes": 5]))
        } catch {
            phase = .failed(error)
        }
    }

    // MARK: Changes from outside

    private enum Disk {
        case same
        /// nil: no longer a text file the editor can open.
        case changed(TextDocumentInfo?)
    }

    /// Whether the file still holds what was last read or saved.
    private func disk() async -> Disk {
        do throws(CoreError) {
            let document = try await CoreClient.readTextDocument(serverID: serverID, relative: relativePath)
            return Self.isSameText(document.text, baseline as String) ? .same : .changed(document)
        } catch  where ["files.not_text", "files.too_large"].contains(error.code) {
            return .changed(nil)
        } catch {
            // Gone or unreadable: nothing to lose, and saving reports its own error.
            return .same
        }
    }

    /// The core reads every line ending as LF, but the text view can hold a pasted CRLF.
    nonisolated static func isSameText(_ disk: String, _ text: String) -> Bool {
        let disk = disk as NSString
        return disk.isEqual(to: text) || disk.isEqual(to: text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    /// Shows what something else wrote to the file, unless there are unsaved edits:
    /// those stay, and saving asks.
    func reloadIfUnedited() async {
        guard isEditable, !isDirty, !isSaving, case .changed(let document) = await disk() else { return }
        // Typing can start while the file is read.
        guard !isDirty, !isSaving else { return }
        await take(document)
    }

    private func take(_ document: TextDocumentInfo?) async {
        guard let document, UInt64(document.text.utf8.count) <= Self.maxEditableBytes, let textView,
            let text = currentText
        else { return await load() }
        hasBOM = document.hasBom
        lineEnding = document.lineEnding
        mixedLineEndings = document.mixedLineEndings
        initialText = document.text
        baseline = document.text as NSString
        // In place, so the focus stays where it is (often the assistant's text field).
        let caret = textView.textSelection.location
        textView.replaceCharacters(in: NSRange(location: 0, length: text.length), with: document.text)
        textView.textSelection = NSRange(location: min(caret, currentText?.length ?? 0), length: 0)
        textDidChange()
    }

    private func askAboutConflict() async -> ConflictAnswer {
        await withCheckedContinuation { continuation in
            conflictAnswer = continuation
            isAskingAboutConflict = true
        }
    }

    /// Called by the editor's alert, and with `cancel` when the editor goes away.
    func answerConflict(_ answer: ConflictAnswer) {
        isAskingAboutConflict = false
        conflictAnswer?.resume(returning: answer)
        conflictAnswer = nil
    }

    // MARK: Text view events

    func attach(_ textView: STTextView) {
        self.textView = textView
        lineCache = nil
        updatePosition()
    }

    /// The view's text without a copy.
    var currentText: NSString? {
        (textView?.textContentManager as? NSTextContentStorage)?.textStorage?.mutableString
    }

    func textDidChange() {
        lineCache = nil
        guard let text = currentText else { return }
        let dirty = text.length != baseline.length || !text.isEqual(to: baseline as String)
        if dirty != isDirty { isDirty = dirty }
        updatePosition()
    }

    func selectionDidChange() {
        updatePosition()
    }

    /// 1-based line and column of the insertion point; columns count UTF-16 units.
    private func updatePosition() {
        guard let text = currentText, let textView else { return }
        let location = min(textView.textSelection.location, text.length)
        var (from, current, lineStart) = (0, 1, 0)
        if let cache = lineCache, cache.location <= location {
            (from, current, lineStart) = (cache.location, cache.line, cache.lineStart)
        }
        var search = NSRange(location: from, length: location - from)
        while search.length > 0 {
            let found = text.range(of: "\n", options: .literal, range: search)
            guard found.location != NSNotFound else { break }
            current += 1
            lineStart = found.location + 1
            search = NSRange(location: lineStart, length: location - lineStart)
        }
        lineCache = (location, current, lineStart)
        let newColumn = location - lineStart + 1
        if current != line { line = current }
        if newColumn != column { column = newColumn }
    }

    #if DEBUG
        /// Capture tooling: types `text` at the end of the document, one character
        /// at a time like a person would, through the same path as the keyboard.
        func typeForCapture(_ text: String) async {
            guard let textView, let length = currentText?.length else { return }
            textView.textSelection = NSRange(location: length, length: 0)
            for character in text {
                textView.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
                try? await Task.sleep(for: .milliseconds(45))
            }
        }
    #endif

    /// Moves the cursor to the start of a 1-based line and scrolls it into view.
    func goTo(line target: Int) {
        guard let textView, let text = currentText else { return }
        var location = 0
        var current = 1
        while current < target, location < text.length {
            let found = text.range(
                of: "\n", options: .literal, range: NSRange(location: location, length: text.length - location))
            guard found.location != NSNotFound else { break }
            location = found.location + 1
            current += 1
        }
        textView.textSelection = NSRange(location: location, length: 0)
        textView.scrollRangeToVisible(NSRange(location: location, length: 0))
        textView.window?.makeFirstResponder(textView)
    }

    // MARK: Saving

    /// Writes the text with the file's BOM and line endings. Only a successful
    /// write updates the saved baseline; on failure the edits stay (FILE-004). When
    /// the file changed on disk meanwhile, the user decides first.
    @discardableResult
    func save(feedback: FeedbackCenter) async -> Bool {
        guard isEditable, isDirty, !isSaving, currentText != nil else { return !isDirty }
        isSaving = true
        defer { isSaving = false }
        if case .changed(let document) = await disk() {
            switch await askAboutConflict() {
            case .overwrite: break
            case .cancel: return false
            case .reload:
                await take(document)
                return false
            }
        }
        guard let text = currentText else { return false }
        let snapshot = String(text)
        do throws(CoreError) {
            try await CoreClient.writeTextDocument(
                serverID: serverID,
                relative: relativePath,
                document: TextDocumentInfo(
                    text: snapshot, hasBom: hasBOM, lineEnding: lineEnding, mixedLineEndings: mixedLineEndings
                )
            )
            baseline = snapshot as NSString
            textDidChange()
            feedback.toast(.success, L10n.t("files.toast.saved"))
            return true
        } catch {
            feedback.showError(L10n.t("files.toast.saveFailed"), message: error.uiText)
            return false
        }
    }
}
