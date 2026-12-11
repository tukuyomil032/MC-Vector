// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import GlassKit
import MCVectorAssistant
import SwiftUI

/// The AI assistant's three settings pages, which are Droppy Code's own pages: AI Assistant
/// (placement, CLIs, mark, history), Models (its Models page as is) and Tool permissions.
struct AssistantSettingsPane: View {
    enum Page { case general, models, tools }

    let page: Page
    @Environment(AssistantPresentation.self) private var assistant
    @State private var modelQuery = ""

    var body: some View {
        if #available(macOS 26, *) {
            ScrollView {
                content
                    .padding(24)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .environment(assistant.settingsModel)
        } else {
            ContentUnavailableView(
                L10n.t("native.settings.assistant"), systemImage: "sparkles",
                description: Text(L10n.t("native.assistant.requiresMacOS26")))
        }
    }

    /// What this page sets, in one line at its top.
    static func headerKey(_ page: Page) -> String {
        switch page {
        case .general: "native.settings.assistantHub.general.detail"
        case .models: "native.settings.assistantHub.models.detail"
        case .tools: "native.settings.assistantHub.tools.detail"
        }
    }

    @available(macOS 26, *)
    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.t(Self.headerKey(page)))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            pageContent
        }
    }

    @available(macOS 26, *)
    @ViewBuilder private var pageContent: some View {
        switch page {
        case .general:
            AssistantGeneralSettingsPage(historyFolder: ConversationStore.defaultRootDirectory)
        case .models:
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    GlassSearchField(
                        text: $modelQuery, prompt: L10n.t("native.settings.assistant.searchModels"),
                        clearLabel: L10n.t("native.settings.clearSearch")
                    )
                    .frame(maxWidth: 260)
                }
                ModelsSettingsPage(query: modelQuery)
            }
        case .tools:
            AssistantToolPermissionsPage(groups: Self.toolGroups)
        }
    }

    /// MC-Vector's tools by group, with their titles in the app's language.
    static var toolGroups: [AssistantToolGroup] {
        MCVectorToolCatalog.groups.map { group in
            AssistantToolGroup(
                id: group.id, title: L10n.t(group.titleKey),
                tools: group.tools.map { tool in
                    AssistantToolGroup.Tool(
                        id: tool.id, title: L10n.t(tool.titleKey), defaultPermission: tool.defaultPermission)
                })
        }
    }
}
