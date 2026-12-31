// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// Create Backup (React create modal): file name, compression level, the
/// server folder's size and a time estimate. A running server asks first and
/// is stopped for the backup, then restarted.
struct CreateBackupSheet: View {
    let model: BackupsModel
    let serverName: String

    @Environment(\.dismiss) private var dismiss
    @Environment(FeedbackCenter.self) private var feedback
    @State private var name = ""
    @State private var compression = 5
    @State private var targetBytes: UInt64?
    @State private var estimateMs: UInt64?
    @State private var isMeasuring = true
    @State private var isCreating = false
    @State private var asksToStop = false
    @State private var failure: CoreError?

    /// The name used when the field stays empty. Made once, as it holds the
    /// time: the file must get the very name the sheet shows.
    @State private var defaultName: String

    init(model: BackupsModel, serverName: String) {
        self.model = model
        self.serverName = serverName
        _defaultName = State(initialValue: CoreClient.manualBackupName(serverName: serverName))
    }

    /// What was typed, or `fallback` when that is empty or only spaces.
    nonisolated static func fileName(typed: String, fallback: String) -> String {
        typed.allSatisfy(\.isWhitespace) ? fallback : typed
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                FormTitle(text: L10n.t("backups.modal.createTitle"))
                Section {
                    TextField(L10n.t("backups.modal.fileName"), text: $name)
                } footer: {
                    Text(L10n.t("backups.modal.fileNameHelp", ["default": defaultName]))
                }
                Section {
                    LabeledContent(L10n.t("backups.modal.compressionLevel")) {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(get: { Double(compression) }, set: { compression = Int($0) }),
                                in: 1...9, step: 1
                            )
                            .frame(width: 180)
                            Text("\(compression)")
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(compression)))
                                .animation(Motion.value, value: compression)
                                .frame(width: 18, alignment: .trailing)
                        }
                    }
                } footer: {
                    Text(L10n.t("backups.modal.compressionHelp"))
                }
                Section {
                    LabeledContent(L10n.t("backups.modal.targetSize")) {
                        if let targetBytes {
                            Text(Int64(targetBytes), format: .byteCount(style: .file))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(targetBytes)))
                        } else if isMeasuring {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("–")
                        }
                    }
                    if let estimateMs {
                        LabeledContent(L10n.t("backups.modal.estimatedTime")) {
                            Text(L10n.t("backups.modal.estimateValue", ["duration": Self.duration(estimateMs)]))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isCreating)
            .animation(Motion.standard, value: targetBytes)

            if let failure {
                InlineErrorBanner(title: L10n.t("backups.toast.createFailed"), message: failure.uiText)
                    .padding(.horizontal, 16)
            }
            HStack {
                Spacer()
                Button(L10n.t("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isCreating)
                Button {
                    Task { await create(stopServer: false) }
                } label: {
                    ZStack {
                        Text(L10n.t("common.create")).opacity(isCreating ? 0 : 1)
                        if isCreating { ProgressView().controlSize(.small) }
                    }
                }
                .glassButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(isCreating)
            }
            .glassButtonStyle()
            .controlSize(.large)
            .padding(16)
        }
        .frame(width: 480)
        .interactiveDismissDisabled(isCreating)
        .onChange(of: model.activity?.hasStarted == true) { _, started in
            if started { dismiss() }
        }
        .navigationTitle(L10n.t("backups.modal.createTitle"))
        .task {
            let measured = await model.estimate()
            withAnimation(Motion.standard) {
                targetBytes = measured.bytes
                estimateMs = measured.durationMs
                isMeasuring = false
            }
            #if DEBUG
                switch CaptureState.requestedID {
                case "BACKUPS-create-sheet":
                    guard measured.bytes != nil else {
                        CaptureState.note("[capture] create sheet size estimate is missing")
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(450))
                    CaptureState.markViewReady(for: "BACKUPS-create-sheet")
                case "BACKUPS-create-stop-confirm":
                    guard measured.bytes != nil else {
                        CaptureState.note("[capture] stop-confirm size estimate is missing")
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                    await create(stopServer: false)
                    for _ in 0..<30 where !asksToStop {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    guard asksToStop else {
                        CaptureState.note("[capture] stop confirmation did not open")
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(450))
                    CaptureState.markViewReady(for: "BACKUPS-create-stop-confirm")
                default:
                    break
                }
            #endif
        }
        .confirmationDialog(
            L10n.t("backups.stopForBackupTitle"), isPresented: $asksToStop
        ) {
            Button(L10n.t("common.confirm")) { Task { await create(stopServer: true) } }
            // Explicit, so it follows the app language rather than the system's.
            Button(L10n.t("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t("backups.confirmStopForBackup", ["name": serverName]))
        }
    }

    private func create(stopServer: Bool) async {
        withAnimation(Motion.standard) { failure = nil }
        isCreating = true
        defer { isCreating = false }
        // The sheet closes as soon as the backup starts (see onChange of
        // hasStarted), so the row behind can be watched sharpening.
        let outcome = await model.create(
            name: Self.fileName(typed: name, fallback: defaultName), compression: compression,
            stopServer: stopServer, feedback: feedback)
        switch outcome {
        case .needsStop: asksToStop = true
        case .done: dismiss()
        // Nil: it failed after the sheet closed, and the model has said so.
        case .failed(let error?): withAnimation(Motion.standard) { failure = error }
        case .failed(nil): break
        }
    }

    private static func duration(_ milliseconds: UInt64) -> String {
        duration(milliseconds, language: L10n.language)
    }

    /// Minutes and seconds, narrow ("1m 5s"), in the app's language.
    nonisolated static func duration(_ milliseconds: UInt64, language: String) -> String {
        Duration.milliseconds(Int64(milliseconds)).formatted(
            .units(allowed: [.minutes, .seconds], width: .narrow).locale(Locale(identifier: language)))
    }
}

/// Edit backup tags and note (React tag editor).
struct BackupTagsSheet: View {
    let model: BackupsModel
    let item: BackupItem

    @Environment(\.dismiss) private var dismiss
    @Environment(FeedbackCenter.self) private var feedback
    @State private var tags: [String] = []
    @State private var newTag = ""
    @State private var note = ""
    @State private var isSaving = false
    @State private var saveError: CoreError?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                FormTitle(text: L10n.t("backups.tagEditor.title"))
                Section {
                    HStack {
                        TextField(
                            L10n.t("backups.tagEditor.tagsLabel"), text: $newTag,
                            prompt: Text(L10n.t("backups.tagEditor.tagsPlaceholder"))
                        )
                        .onSubmit(addTag)
                        Button(L10n.t("backups.tagEditor.addTag"), action: addTag)
                            .glassButtonStyle()
                            .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if tags.isEmpty {
                        Text(L10n.t("backups.tagEditor.noTags")).foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                TagChip(text: tag) {
                                    withAnimation(Motion.snappy) { tags.removeAll { $0 == tag } }
                                }
                                .transition(.motionPop)
                            }
                        }
                    }
                } header: {
                    Text(item.name)
                }
                Section(L10n.t("backups.tagEditor.noteLabel")) {
                    TextEditor(text: $note)
                        .frame(minHeight: 80)
                        .overlay(alignment: .topLeading) {
                            if note.isEmpty {
                                Text(L10n.t("backups.tagEditor.notePlaceholder"))
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 1)
                                    .allowsHitTesting(false)
                            }
                        }
                }
            }
            .formStyle(.grouped)

            if let saveError {
                InlineErrorBanner(title: L10n.t("backups.toast.tagSaveFailed"), message: saveError.uiText)
                    .padding(.horizontal, 16)
            }
            HStack {
                Spacer()
                Button(L10n.t("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSaving)
                Button(L10n.t("common.save")) {
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        let error = await model.saveTags(item, tags: tags, note: note, feedback: feedback)
                        if let error {
                            withAnimation(Motion.standard) { saveError = error }
                        } else {
                            dismiss()
                        }
                    }
                }
                .glassButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving)
            }
            .glassButtonStyle()
            .controlSize(.large)
            .padding(16)
        }
        .frame(width: 460)
        .interactiveDismissDisabled(isSaving)
        // A failed save is about the old input; editing starts over.
        .onChange(of: tags) { saveError = nil }
        .onChange(of: note) { saveError = nil }
        .navigationTitle(L10n.t("backups.tagEditor.title"))
        .onAppear {
            tags = item.tags
            note = item.note
        }
    }

    private func addTag() {
        guard let added = Self.adding(newTag, to: tags) else { return }
        withAnimation(Motion.snappy) { tags = added }
        newTag = ""
    }

    /// The tags with `text` added, trimmed; nil for an empty or repeated tag.
    nonisolated static func adding(_ text: String, to tags: [String]) -> [String]? {
        let tag = text.trimmingCharacters(in: .whitespaces)
        guard !tag.isEmpty, !tags.contains(tag) else { return nil }
        return tags + [tag]
    }
}
