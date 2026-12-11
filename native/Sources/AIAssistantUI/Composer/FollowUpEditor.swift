// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): localized composer UI text; separated UI module with macOS 26 availability; Retain the inline editor for queued follow-ups. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// Edits a queued follow-up in place. The text and files being edited live on the thread
/// (`ThreadRuntime.followUpEdit`), not here, so the editor closing with the thread and
/// opening again later shows the edit exactly as it was left.
@available(macOS 26, *)
struct FollowUpEditor: View {
    @Bindable var edit: PromptEdit
    let runtime: ThreadRuntime

    var body: some View {
        PromptEditor(
            title: t("native.assistant.composer.follow_up.edit_title", "Edit follow-up"),
            text: $edit.text,
            attachments: $edit.attachments,
            onSubmit: save,
            onCancel: cancel
        ) {
        } actions: {
            Button(role: .cancel, action: cancel) {
                Text(verbatim: t("native.assistant.composer.action.cancel", "Cancel"))
            }
            .assistantGlassButton()
            Button(action: save) {
                Text(verbatim: t("native.assistant.composer.action.save", "Save"))
            }
            .assistantGlassButton(prominent: true)
            .disabled(edit.isEmpty)
        }
    }

    private func save() {
        guard !edit.isEmpty else { return }
        runtime.updateFollowUp(edit.id, text: edit.text, attachments: edit.attachments)
        runtime.followUpEdit = nil
    }

    private func cancel() {
        runtime.followUpEdit = nil
    }
}
