// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// First step of "Add Server" (React AddServerChoiceModal): create a new
/// server or import an existing folder.
struct AddServerChoiceSheet: View {
    enum Choice: Hashable {
        case create
        case importFolder
    }

    @Environment(AppState.self) private var app
    @State private var choice: Choice?

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("addServer.choice.title"), selection: $choice) {
                    ChoiceRow(
                        title: L10n.t("addServer.choice.newServer"),
                        hint: L10n.t("addServer.choice.newServerHint")
                    )
                    .tag(Choice?.some(.create))
                    ChoiceRow(
                        title: L10n.t("addServer.choice.importServer"),
                        hint: L10n.t("addServer.choice.importServerHint")
                    )
                    .tag(Choice?.some(.importFolder))
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            } header: {
                Text(L10n.t("addServer.choice.title"))
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.t("common.cancel")) { app.activeSheet = nil }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.t("common.next")) {
                    if let sheet = AddServerChoiceRules.nextSheet(for: choice) { app.activeSheet = sheet }
                }
                .disabled(!AddServerChoiceRules.canContinue(choice))
            }
        }
    }
}

private struct ChoiceRow: View {
    let title: String
    let hint: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(hint)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// What Next does with the chosen option.
enum AddServerChoiceRules {
    /// Next needs a choice.
    static func canContinue(_ choice: AddServerChoiceSheet.Choice?) -> Bool { choice != nil }

    /// The sheet a choice opens; nil when nothing is chosen.
    static func nextSheet(for choice: AddServerChoiceSheet.Choice?) -> ActiveSheet? {
        switch choice {
        case .create: ActiveSheet.addServer
        case .importFolder: ActiveSheet.importServer
        case nil: nil
        }
    }
}
