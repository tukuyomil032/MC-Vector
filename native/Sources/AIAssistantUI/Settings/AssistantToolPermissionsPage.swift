// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added; per-tool permissions for the host's tools, in Droppy Code's settings components. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// One group of the host's tools, for the permissions page.
public struct AssistantToolGroup: Identifiable, Sendable {
    public struct Tool: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let defaultPermission: ToolPermission
        public init(id: String, title: String, defaultPermission: ToolPermission) {
            self.id = id
            self.title = title
            self.defaultPermission = defaultPermission
        }
    }

    public let id: String
    public let title: String
    public let tools: [Tool]
    public init(id: String, title: String, tools: [Tool]) {
        self.id = id
        self.title = title
        self.tools = tools
    }
}

/// Settings › Tool permissions: for each tool, whether it runs on its own, asks, asks every
/// time, or never runs. A tool that is never allowed by default asks once before it can be.
@available(macOS 26, *)
public struct AssistantToolPermissionsPage: View {
    @Environment(AppModel.self) private var model
    let groups: [AssistantToolGroup]

    @State private var pendingAllow: (tool: AssistantToolGroup.Tool, permission: ToolPermission)?

    public init(groups: [AssistantToolGroup]) {
        self.groups = groups
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Chrome.sectionSpacing) {
            ForEach(groups) { group in
                ChromeSection(title: group.title) {
                    ChromeCard {
                        ForEach(Array(group.tools.enumerated()), id: \.element.id) { index, tool in
                            if index > 0 { ChromeRowDivider() }
                            row(tool)
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            t("native.assistant.settings.tools.allow.title", "Let the assistant use this?"),
            isPresented: Binding(get: { pendingAllow != nil }, set: { if !$0 { pendingAllow = nil } })
        ) {
            Button(t("native.assistant.settings.tools.allow.confirm", "Allow"), role: .destructive) {
                if let pending = pendingAllow { set(pending.permission, for: pending.tool) }
                pendingAllow = nil
            }
        } message: {
            Text(
                verbatim: t(
                    "native.assistant.settings.tools.allow.message",
                    "“{tool}” can't be undone. The assistant will be able to ask for it, and it runs once you approve.",
                    ["tool": pendingAllow?.tool.title ?? ""]))
        }
    }

    private func row(_ tool: AssistantToolGroup.Tool) -> some View {
        let current = model.settings.toolPermissions[tool.id] ?? tool.defaultPermission
        return ChromeRow(
            title: tool.title,
            detail: current == tool.defaultPermission ? nil : Self.defaultNote(tool.defaultPermission)
        ) {
            HStack(spacing: 6) {
                if current != tool.defaultPermission {
                    ChromeCapsule {
                        ChromeIconButton(
                            symbol: "arrow.uturn.backward", isEnabled: true,
                            help: t("native.assistant.settings.tools.reset", "Back to the default")
                        ) {
                            withAnimation(Chrome.hover) { model.settings.toolPermissions[tool.id] = nil }
                        }
                    }
                }
                GlassPickerButton(
                    options: ToolPermission.allCases.map { ($0, Self.title($0)) },
                    selection: Binding(get: { current }, set: { choose($0, for: tool) }),
                    symbol: { Self.symbol($0) })
            }
        }
    }

    private func choose(_ permission: ToolPermission, for tool: AssistantToolGroup.Tool) {
        if Self.needsConfirmation(to: permission, default: tool.defaultPermission) {
            pendingAllow = (tool, permission)
        } else {
            set(permission, for: tool)
        }
    }

    private func set(_ permission: ToolPermission, for tool: AssistantToolGroup.Tool) {
        withAnimation(Chrome.hover) {
            model.settings.toolPermissions[tool.id] = permission == tool.defaultPermission ? nil : permission
        }
    }

    /// Letting the assistant use a tool that is never allowed by default asks first.
    static func needsConfirmation(to permission: ToolPermission, default defaultPermission: ToolPermission) -> Bool {
        defaultPermission == .forbidden && permission != .forbidden
    }

    static func title(_ permission: ToolPermission) -> String {
        switch permission {
        case .auto: t("native.assistant.settings.tools.auto", "Automatic")
        case .approve: t("native.assistant.settings.tools.approve", "Ask")
        case .alwaysConfirm: t("native.assistant.settings.tools.alwaysConfirm", "Ask every time")
        case .forbidden: t("native.assistant.settings.tools.forbidden", "Never")
        }
    }

    static func symbol(_ permission: ToolPermission) -> String {
        switch permission {
        case .auto: "bolt"
        case .approve: "hand.raised"
        case .alwaysConfirm: "exclamationmark.shield"
        case .forbidden: "nosign"
        }
    }

    static func defaultNote(_ permission: ToolPermission) -> String {
        t("native.assistant.settings.tools.default", "Default: {permission}", ["permission": title(permission)])
    }
}
