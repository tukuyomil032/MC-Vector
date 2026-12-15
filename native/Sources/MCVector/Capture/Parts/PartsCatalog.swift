// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AIAssistantUI
    import AppKit
    import MCVectorAssistant
    import MCVectorCore
    import SwiftUI

    /// One UI part that `native/scripts/parts.sh` can write to a PNG, built from the app's own
    /// views and data (the fixture server, the real assistant session and preview provider).
    @available(macOS 26, *)
    @MainActor
    struct UIPart {
        enum Method: String {
            /// ImageRenderer at 3x. Only for parts without Liquid Glass, materials or scroll views,
            /// which ImageRenderer leaves out.
            case renderer
            /// A transparent window captured by the script, at the display's scale.
            case window
            /// A window with a real toolbar (items that are glass only inside a toolbar).
            case toolbarWindow
            /// A window whose content opens a popover; the popover's own window is captured.
            case popover
        }

        let id: String
        let group: String
        let title: String
        let method: Method
        let width: CGFloat
        /// Nil: the part's own height.
        var height: CGFloat?
        /// Draws the settings window's background under the part (pages whose text sits on it).
        var backdrop = false
        /// toolbarWindow only: drags a toolbar switch with real mouse events and is captured while held.
        var drag: ToolbarDrag?
        let make: (PartsContext) async throws -> AnyView
    }

    /// Which toolbar switch to press (0 = leftmost) and how far to drag from its first segment
    /// toward the second (0...1). 0.4 keeps the lens between the two; further, it snaps over.
    struct ToolbarDrag: Equatable {
        let control: Int
        let fraction: CGFloat
    }

    enum PartsError: Error, CustomStringConvertible {
        case unknownPart(String)
        case noServer
        case noPreview(String)
        case noImage
        case captureTimedOut
        case accessibilityRequired
        case noPopover
        case noModel(String)
        case noSegmentedControl
        case notInFront

        var description: String {
            switch self {
            case .notInFront: "the part's window is not in front (another app is in use); nothing was pressed"
            case .accessibilityRequired:
                "dragging needs Accessibility: allow \"MC-Vector Native\" in System Settings > Privacy & Security"
            case .noSegmentedControl: "no segmented control in the toolbar"
            case .noPopover: "the popover did not open"
            case .noModel(let name): "no model named \(name) in the catalog"
            case .unknownPart(let id): "unknown part \(id)"
            case .noServer: "the fixture has no server-1"
            case .noPreview(let tool): "no approval preview for \(tool)"
            case .noImage: "nothing was drawn"
            case .captureTimedOut: "the script did not capture the window"
            }
        }
    }

    /// The app objects the parts share: the fixture's server list, a server runtime and the
    /// assistant's sessions, made the way the app makes them.
    @available(macOS 26, *)
    @MainActor
    final class PartsContext {
        static let serverID = "server-1"

        let app = AppState()
        let feedback = FeedbackCenter()
        lazy var runtime = ServerRuntime(feedback: feedback)
        let assistant = AssistantPresentation()
        lazy var updater = AppUpdater()
        /// A saved conversation of server-1 to show in the chat parts (`--parts-thread`).
        let threadID: UUID?

        private lazy var factory = AssistantSessionFactory(
            settings: assistant.settings, localizer: { key, arguments in L10n.t(key, arguments) })
        private var sessions: [String: AssistantSession] = [:]

        init(threadID: UUID?) {
            self.threadID = threadID
            // The chat UI's strings come from the app's catalog, as in AssistantSessions.
            AssistantStrings.lookup = { key, arguments in
                let text = L10n.t(key, arguments)
                return text == key ? nil : text
            }
        }

        func server() async throws -> ServerProfile {
            if app.servers.isEmpty { await app.reloadServers() }
            guard let server = app.servers.first(where: { $0.id == Self.serverID }) else { throw PartsError.noServer }
            return server
        }

        /// A conversation of server-1: `restored` opens the saved one, otherwise a new one.
        /// `key` keeps parts that change the conversation (approvals) apart.
        func session(key: String, restored: Bool) async throws -> AssistantSession {
            if let existing = sessions[key] { return existing }
            let server = try await server()
            let made = try await factory.startSession(
                serverID: server.id, serverName: server.name,
                control: RuntimeServerControl(runtime: runtime, serverID: server.id),
                threadID: restored ? threadID : nil)
            sessions[key] = made
            return made
        }

        /// Asks for approval of an MC-Vector tool as Claude Code does and waits for the preview.
        func requestApproval(
            in session: AssistantSession, tool: String, input: JSONValue
        ) async throws {
            let name = "mcp__\(AssistantSessionFactory.mcpServerName)__\(tool)"
            let id = "parts-\(tool)"
            // The model searches before it installs; the search is what gives the card the
            // plugin's name, icon and summary.
            if tool == "install_plugin" {
                _ = try await session.callToolForCapture("search_plugins", arguments: PartsCatalog.pluginSearchInput)
            }
            session.runtime.requestApprovalForCapture(id: id, toolName: name, input: input)
            for _ in 0..<300 where session.runtime.previews[id] == nil {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard session.runtime.previews[id] != nil else { throw PartsError.noPreview(tool) }
        }

        func endSessions() async {
            for session in sessions.values { await session.end() }
        }
    }

    @available(macOS 26, *)
    @MainActor
    enum PartsCatalog {
        // MARK: Tool calls shown on the approval cards

        static let propertiesInput: JSONValue = [
            "changes": ["max-players": "40", "motd": "Welcome to Survival"]
        ]
        /// LuckPerms on Modrinth: it has versions for the fixture's Paper 1.21.10.
        static let pluginInput: JSONValue = ["id": "modrinth:Vebnzrzj"]
        static let pluginSearchInput: JSONValue = ["query": "LuckPerms", "source": "modrinth"]
        static let upgradeInput: JSONValue = ["version": "1.21.11"]
        static let trashInput: JSONValue = ["entries": ["logs/latest.log", "empty"]]

        static let all: [UIPart] = assistantParts + settingsParts + pluginParts

        static func part(_ id: String) -> UIPart? { all.first { $0.id == id } }

        // MARK: AI assistant

        private static var assistantParts: [UIPart] {
            [
                // The mark above a new conversation, in its first style (Settings › Mark › Colour).
                UIPart(
                    id: "ai-mark", group: "AI assistant", title: "Assistant mark (Colour)",
                    method: .renderer, width: 200, height: 200
                ) { _ in
                    AnyView(AssistantMark(style: .gradient, size: 180))
                },
                UIPart(
                    id: "ai-effort-ultra", group: "AI assistant", title: "Effort popover: 6.2 Astra at Ultra",
                    method: .popover, width: 540, height: 620, backdrop: true
                ) { context in
                    try await effortPopover(context, provider: .codex, modelName: "6.2 Astra", effort: "ultra")
                },
                UIPart(
                    id: "ai-chat", group: "AI assistant", title: "Conversation (saved thread)",
                    method: .window, width: 440, height: 760, backdrop: true
                ) { context in
                    let session = try await context.session(key: "chat", restored: true)
                    return try await chat(session, context: context)
                },
                UIPart(
                    id: "ai-chat-approval", group: "AI assistant", title: "Conversation with a plugin approval",
                    method: .window, width: 440, height: 900, backdrop: true
                ) { context in
                    let session = try await context.session(key: "chat-approval", restored: true)
                    try await context.requestApproval(in: session, tool: "install_plugin", input: pluginInput)
                    return try await chat(session, context: context)
                },
                UIPart(
                    id: "ai-new-thread", group: "AI assistant", title: "New conversation",
                    method: .window, width: 440, height: 560, backdrop: true
                ) { context in
                    let session = try await context.session(key: "new", restored: false)
                    return try await chat(session, context: context)
                },
                approvalPart(
                    "ai-approval-properties", "Approval: server.properties diff", "update_server_properties",
                    propertiesInput),
                approvalPart("ai-approval-plugin", "Approval: plugin with version list", "install_plugin", pluginInput),
                approvalPart("ai-approval-upgrade", "Approval: server version change", "upgrade_server", upgradeInput),
                approvalPart("ai-approval-trash", "Approval: move to the Trash", "trash_files", trashInput),
                UIPart(
                    id: "ai-plugin-versions", group: "AI assistant", title: "Plugin version list",
                    method: .window, width: 420, height: 214, backdrop: true
                ) { context in
                    let session = try await context.session(key: "versions", restored: false)
                    try await context.requestApproval(in: session, tool: "install_plugin", input: pluginInput)
                    guard case .plugin(let plugin)? = session.runtime.previews["parts-install_plugin"] else {
                        throw PartsError.noPreview("install_plugin")
                    }
                    return AnyView(
                        VersionListPart(
                            choices: plugin.versions.map(PluginVersionChoice.init(preview:)),
                            selected: plugin.selectedVersionID))
                },
            ]
        }

        private static func approvalPart(_ id: String, _ title: String, _ tool: String, _ input: JSONValue) -> UIPart {
            UIPart(id: id, group: "AI assistant", title: title, method: .window, width: 440) { context in
                let session = try await context.session(key: id, restored: false)
                try await context.requestApproval(in: session, tool: tool, input: input)
                return AnyView(
                    ApprovalCardCapture(runtime: session.runtime)
                        .environment(session.model)
                        .environment(\.assistantPluginVersionPicker, versionPicker))
            }
        }

        /// A new conversation on `modelName` at `effort`, with the composer's model chip opening its
        /// effort popover (the real `ModelEffortPanel`).
        private static func effortPopover(
            _ context: PartsContext, provider: ProviderKind, modelName: String, effort: String
        ) async throws -> AnyView {
            let session = try await context.session(key: "effort", restored: false)
            let registry = session.model.providers
            await registry.loadCatalog(provider)
            guard
                let option = registry.models(for: provider).first(where: {
                    $0.name == modelName || $0.shortName == modelName || $0.resolvedChipName == modelName
                })
            else { throw PartsError.noModel(modelName) }
            session.model.updateThread(session.runtime.threadID) { thread in
                thread.provider = provider
                thread.model = option.id
                thread.effort = option.efforts.contains(effort) ? effort : option.efforts.last
            }
            CaptureRun.opensModelPopover = true
            // The popover hangs below the chip; plain window background under it keeps the
            // conversation's edge from showing through its glass.
            let conversation = try await chat(session, context: context)
            return AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    conversation.frame(width: 440, height: 400)
                    Color.clear.frame(height: 220)
                }
                .frame(maxWidth: .infinity, alignment: .leading))
        }

        private static func chat(_ session: AssistantSession, context: PartsContext) async throws -> AnyView {
            let server = try await context.server()
            // Let a restored thread load its history before the window is captured.
            for _ in 0..<50 where session.runtime.isLoadingHistory {
                try await Task.sleep(for: .milliseconds(100))
            }
            return AnyView(
                AssistantChatView(runtime: session.runtime, serverRoot: server.path, serverName: server.name)
                    .environment(session.model)
                    .environment(\.assistantPluginVersionPicker, versionPicker))
        }

        /// Install cards pick a version from the same list as the Plugins screen (as in
        /// AssistantConversationHost).
        private static let versionPicker: PluginVersionPickerBuilder = { versions, selection in
            AnyView(
                PluginVersionList(
                    choices: versions.map(PluginVersionChoice.init(preview:)), selection: selection,
                    maxVisibleRows: 4))
        }

        // MARK: Settings

        private static var settingsParts: [UIPart] {
            [
                UIPart(
                    id: "settings-ai-hub", group: "Settings", title: "AI Assistant hub",
                    method: .window, width: 640, height: 530, backdrop: true
                ) { context in
                    AnyView(AssistantSettingsHub { _ in }.environment(context.assistant))
                },
                // Heights end at a section's edge, so no row is cut through.
                settingsPage("settings-ai-general", "AI Assistant › General", .general, height: 520),
                settingsPage("settings-ai-models", "AI Assistant › Models", .models, height: 652),
                settingsPage("settings-ai-permissions", "AI Assistant › Permissions", .tools, height: 424),
                // Narrow pages for release art: one tile shows their top at full size and its edge
                // cuts the rest (render-peek), so they run past what a tile shows.
                settingsPage(
                    // Below about 560 pt the Mark row drops its title.
                    "settings-ai-general-narrow", "AI Assistant › General (narrow)", .general, height: 560, width: 560),
                settingsPage(
                    "settings-ai-permissions-narrow", "AI Assistant › Permissions (narrow)", .tools, height: 520,
                    width: 480),
                UIPart(
                    id: "settings-ai-hub-narrow", group: "Settings", title: "AI Assistant hub (narrow)",
                    method: .window, width: 480, height: 560, backdrop: true
                ) { context in
                    AnyView(AssistantSettingsHub { _ in }.environment(context.assistant))
                },
                UIPart(
                    id: "settings-updates", group: "Settings", title: "Update check",
                    method: .window, width: 640, height: 140, backdrop: true
                ) { context in
                    AnyView(
                        Form { UpdateCheckSection() }
                            .formStyle(.grouped)
                            .environment(context.updater))
                },
                UIPart(
                    id: "settings-updates-narrow", group: "Settings", title: "Update check (narrow)",
                    method: .window, width: 440, height: 140, backdrop: true
                ) { context in
                    AnyView(
                        Form { UpdateCheckSection() }
                            .formStyle(.grouped)
                            .environment(context.updater))
                },
            ]
        }

        private static func settingsPage(
            _ id: String, _ title: String, _ page: AssistantSettingsPane.Page, height: CGFloat, width: CGFloat = 640
        ) -> UIPart {
            UIPart(
                id: id, group: "Settings", title: title, method: .window, width: width, height: height, backdrop: true
            ) { context in
                AnyView(AssistantSettingsPane(page: page).environment(context.assistant))
            }
        }

        // MARK: Plugins

        private static var pluginParts: [UIPart] {
            [
                toolbarPart("plugins-toolbar", "Browse/Installed and site switches", drag: nil),
                toolbarPart(
                    "plugins-toolbar-drag-tab", "Switches, Browse dragged toward Installed",
                    drag: ToolbarDrag(control: 0, fraction: 0.4)),
                toolbarPart(
                    "plugins-toolbar-drag-source", "Switches, Modrinth dragged toward Hangar",
                    // Its segments are narrower, so it is dragged further for the lens to lift.
                    drag: ToolbarDrag(control: 1, fraction: 0.55)),
            ]
        }

        private static func toolbarPart(_ id: String, _ title: String, drag: ToolbarDrag?) -> UIPart {
            UIPart(
                id: id, group: "Plugins", title: title, method: .toolbarWindow, width: 520, height: 56, drag: drag
            ) { context in
                let model = PluginsModel(server: try await context.server())
                // The Installed count, as the Plugins view shows it once loaded.
                await model.reloadInstalled(checkUpdates: false)
                return AnyView(
                    Color.clear
                        .toolbar(id: "parts.plugins") { PluginsToolbarSwitches(model: model) })
            }
        }
    }

    /// The plugin version list on its own, with the tool's pick selected.
    @available(macOS 26, *)
    private struct VersionListPart: View {
        let choices: [PluginVersionChoice]
        @State var selected: String?

        var body: some View {
            // Four rows, as on the install card.
            PluginVersionList(choices: choices, selection: $selected, maxVisibleRows: 4)
                .padding(12)
        }
    }
#endif
