// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit

/// FilesKit's messages, in the app's own toasts and dialogs.
extension FeedbackCenter: FilesFeedback {
    func show(_ toast: FilesToast) {
        let kind: ToastKind =
            switch toast.kind {
            case .success: .success
            case .info: .info
            case .warning: .warning
            case .error: .error
            }
        self.toast(kind, toast.title)
    }

    func ask(_ confirmation: FilesConfirmation) async -> Bool {
        await confirm(
            title: confirmation.title, description: confirmation.description,
            confirmLabel: confirmation.confirmLabel, isDanger: confirmation.isDanger)
    }

    func ask(_ prompt: FilesPrompt) async -> String? {
        await self.prompt(
            title: prompt.title, label: prompt.label, defaultValue: prompt.defaultValue,
            placeholder: prompt.placeholder, confirmLabel: prompt.confirmLabel,
            selectsBaseName: prompt.selectsBaseName)
    }
}
