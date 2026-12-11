// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added for the host's UI Playground; draws an approval card body from sample data. Not the original Droppy Code.
//
// An approval card's body for a sample preview, with the "back up first" checkbox and the
// approve buttons, so the host can show every card without starting a conversation.

import AIAssistantCore
import SwiftUI

@available(macOS 26, *)
public struct ApprovalPreviewSample: View {
    let title: String
    let preview: ApprovalPreview
    let detail: ApprovalDetail
    @State private var versionID: String?
    @State private var backupFirst = true

    public init(title: String, preview: ApprovalPreview, detail: ApprovalDetail = .detailed) {
        self.title = title
        self.preview = preview
        self.detail = detail
        if case .plugin(let plugin) = preview { _versionID = State(initialValue: plugin.selectedVersionID) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title).font(.headline)
            ApprovalPreviewView(preview: preview, detail: detail, requestID: title, versionSelection: $versionID)
            if preview.offersBackupFirst {
                Toggle(isOn: $backupFirst) {
                    Text(verbatim: t("native.assistant.approval.backupFirst", "Back up the server first"))
                        .font(.callout)
                }
                .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button(t("native.assistant.approval.sample.deny", "Deny")) {}
                    .assistantGlassButton()
                Button(t("native.assistant.approval.sample.approve", "Approve")) {}
                    .assistantGlassButton(prominent: true)
                    .tint(preview.danger ? Chrome.danger : nil)
            }
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder((preview.danger ? Chrome.danger : Chrome.warning).opacity(0.35), lineWidth: 1)
        }
    }
}
