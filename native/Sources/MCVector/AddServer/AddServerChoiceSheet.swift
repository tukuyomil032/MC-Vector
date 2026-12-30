// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// First step of "Add Server" (React AddServerChoiceModal): create a new
/// server or import an existing folder.
/// A compact list of the two ways, then Cancel and Next, on the sheet's own
/// background (HIG: sheets stay standard; no glass behind the content).
struct AddServerChoiceSheet: View {
    enum Choice: Hashable, CaseIterable {
        case create
        case importFolder

        var titleKey: String { self == .create ? "addServer.choice.newServer" : "addServer.choice.importServer" }
        var hintKey: String {
            self == .create ? "addServer.choice.newServerHint" : "addServer.choice.importServerHint"
        }
        var symbol: String { self == .create ? "sparkles" : "folder.badge.plus" }
    }

    @Environment(AppState.self) private var app
    @State private var choice: Choice?

    static let width: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.t("addServer.choice.title")).font(.headline)
            VStack(spacing: 8) {
                ForEach(Choice.allCases, id: \.self) { option in
                    ChoiceRow(option: option, isSelected: choice == option) {
                        withAnimation(Motion.snappy) { choice = option }
                    }
                }
            }
            HStack {
                Spacer()
                Button(L10n.t("common.cancel")) { app.activeSheet = nil }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t("common.next")) {
                    if let sheet = AddServerChoiceRules.nextSheet(for: choice) { app.activeSheet = sheet }
                }
                .glassButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(!AddServerChoiceRules.canContinue(choice))
            }
            .glassButtonStyle()
        }
        .padding(20)
        .frame(width: Self.width)
    }
}

/// One way to add a server: a small symbol, the title and one line of hint,
/// with a radio mark. The chosen row gets an accent outline.
private struct ChoiceRow: View {
    let option: AddServerChoiceSheet.Choice
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: select) {
            HStack(spacing: 10) {
                Image(systemName: option.symbol)
                    .foregroundStyle(.tint)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t(option.titleKey))
                    Text(L10n.t(option.hintKey))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(isSelected ? 0.08 : 0), in: shape)
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
