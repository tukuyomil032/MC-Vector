// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localize message editor controls and guidance; retain message editing; remove Git previews and file restoration controls. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// Edits a message already sent. Its text and files come back to be changed, and sending
/// replaces this message and the conversation after it. The edit lives on the thread
/// (`ThreadRuntime.messageEdit`), so closing and reopening the editor restores its draft.
@available(macOS 26, *)
struct MessageEditor: View {
    @Bindable var edit: PromptEdit
    let runtime: ThreadRuntime
    @State private var error: String?
    @State private var isSending = false

    init(edit: PromptEdit, runtime: ThreadRuntime) {
        self.edit = edit
        self.runtime = runtime
    }

    var body: some View {
        PromptEditor(
            title: t("native.assistant.chat.editMessage", "Edit message"),
            text: $edit.text,
            attachments: $edit.attachments,
            onSubmit: send,
            onCancel: cancel
        ) {
            Text(
                verbatim: t(
                    "native.assistant.chat.editMessageWarning", "Sending replaces this message and everything after it."
                )
            )
            .font(.callout)
            .foregroundStyle(Chrome.secondaryText)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Chrome.danger)
            }
        } actions: {
            Button(role: .cancel, action: cancel) {
                Text(verbatim: t("native.assistant.chat.cancel", "Cancel"))
            }
            .assistantGlassButton()
            Button(action: send) {
                Text(verbatim: t("native.assistant.chat.send", "Send"))
            }
            .assistantGlassButton(prominent: true)
            .disabled(!canSend)
        }
        .disabled(isSending)
    }

    private var canSend: Bool {
        return !edit.isEmpty && !isSending && !runtime.isRunning
    }

    private func send() {
        guard canSend else { return }
        isSending = true
        error = nil
        Task {
            do {
                try await runtime.resend(edit.id, text: edit.text, attachments: edit.attachments, restoreFiles: false)
                runtime.messageEdit = nil
            } catch {
                self.error = error.localizedDescription
            }
            isSending = false
        }
    }

    private func cancel() {
        runtime.messageEdit = nil
    }
}
