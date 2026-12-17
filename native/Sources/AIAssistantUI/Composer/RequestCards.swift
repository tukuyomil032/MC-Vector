// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module for macOS 15 and later; retained approval and question request cards and localized approval text; plugin version choice, "back up first" and danger styling sent with the approval; MC-Vector tools from Apple Intelligence arrive without the mcp__mcvector__ prefix. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

struct ApprovalCard: View {
    let request: ApprovalRequest
    let runtime: ThreadRuntime
    @Environment(AppModel.self) private var model
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false

    /// The plugin version picked on an install card (nil until the card picks its default).
    @State private var versionID: String?
    /// The install preview for the picked version, when it is not the one the tool reported.
    @State private var pickedPlugin: PreviewPlugin?
    @State private var isRefreshingPlugin = false
    /// "Back up first" on cards that offer it; on by default.
    @State private var backupFirst = true

    /// What an MC-Vector tool reported about the change it wants to make, updated for the
    /// version picked on the card.
    private var preview: ApprovalPreview? {
        if let pickedPlugin { return .plugin(pickedPlugin) }
        return runtime.previews[request.id]
    }

    private var reportedPlugin: PreviewPlugin? {
        if case .plugin(let plugin) = runtime.previews[request.id] { return plugin }
        return nil
    }

    /// What goes back with an approval: the version and the backup choice, when the card offered them.
    private var choices: ApprovalChoices? {
        let choices = ApprovalChoices(
            backupFirst: preview?.offersBackupFirst == true ? backupFirst : nil,
            pluginVersionID: reportedPlugin.flatMap { $0.versions.count > 1 ? versionID : nil })
        return choices.isEmpty ? nil : choices
    }

    private func answer(_ option: ApprovalRequest.Option) {
        guard option.role == .approve || option.role == .approveAlways, let choices else {
            runtime.resolve(request, option: option)
            return
        }
        Task { await runtime.resolveApproval(requestID: request.id, optionID: option.id, choices: choices) }
    }

    /// Prepares the install again for the picked version, so the card shows its file and needs.
    private func refreshPlugin(for id: String?) async {
        guard let reported = reportedPlugin, let id, id != reported.selectedVersionID,
            let toolName = request.toolName, case .object(var arguments)? = request.toolInput,
            let provider = model.previewProvider
        else {
            pickedPlugin = nil
            return
        }
        arguments["version"] = .string(id)
        isRefreshingPlugin = true
        let fresh = await provider.pluginPreview(toolName: toolName, arguments: .object(arguments))
        isRefreshingPlugin = false
        guard versionID == id else { return }
        withAnimation(.snappy(duration: 0.25)) { pickedPlugin = fresh }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: serverAction?.symbol ?? request.symbol)
                    .foregroundStyle(Chrome.warning)
                Text(verbatim: headline)
                    .font(.headline)
                Spacer()
            }
            if let serverAction {
                if let preview {
                    ApprovalPreviewView(
                        preview: preview, detail: model.settings.approvalDetail, requestID: request.id,
                        versionSelection: $versionID
                    )
                    .opacity(isRefreshingPlugin ? 0.6 : 1)
                    if preview.offersBackupFirst {
                        Toggle(isOn: $backupFirst) {
                            Text(verbatim: t("native.assistant.approval.backupFirst", "Back up the server first"))
                                .font(.callout)
                        }
                        .toggleStyle(.checkbox)
                    }
                } else {
                    Text(verbatim: serverAction.explanation)
                        .font(.callout)
                }
                // The tool's own name, small, for anyone who wants to know exactly what runs.
                Text(request.title)
                    .font(.caption2.monospaced())
                    .foregroundStyle(Chrome.secondaryText.opacity(0.8))
                    .textSelection(.enabled)
            } else {
                switch request.kind {
                case .command:
                    Text(request.title)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(8)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10, style: .continuous))
                case .plan:
                    Text(
                        verbatim: t(
                            "native.assistant.approval.headline.approvePlan",
                            "Approve the plan above to let the agent start building.")
                    )
                    .font(.callout)
                    .foregroundStyle(Chrome.secondaryText)
                default:
                    Text(request.title)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
            if let detail = request.detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Chrome.secondaryText)
                    .lineLimit(3)
            }
            if let reason = request.reason, !reason.isEmpty {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(Chrome.secondaryText)
            }
            HStack(spacing: 8) {
                Spacer()
                // Only the card at the top of the stack answers to the chord: two cards both
                // claiming it left neither of them reliably approving.
                let ownsShortcut = request.id == runtime.approvals.first?.id
                let isDanger = preview?.danger == true
                ForEach(request.options.reversed()) { option in
                    if option.role == .approve {
                        if performanceMode {
                            Button(label(option)) { answer(option) }
                                .buttonStyle(.borderedProminent)
                                .tint(isDanger ? Chrome.danger : nil)
                                .keyboardShortcut(ownsShortcut ? KeyboardShortcut(.return, modifiers: .command) : nil)
                        } else {
                            Button(label(option)) { answer(option) }
                                .assistantGlassButton(prominent: true)
                                .tint(isDanger ? Chrome.danger : nil)
                                .keyboardShortcut(ownsShortcut ? KeyboardShortcut(.return, modifiers: .command) : nil)
                        }
                    } else {
                        if performanceMode {
                            Button(label(option)) { answer(option) }
                                .buttonStyle(.bordered)
                        } else {
                            Button(label(option)) { answer(option) }
                                .assistantGlassButton()
                        }
                    }
                }
                .disabled(isRefreshingPlugin)
            }
        }
        .padding(16)
        .modifier(RequestCardSurface())
        .overlay {
            if preview?.danger == true {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Chrome.danger.opacity(0.45), lineWidth: 1)
            }
        }
        // Start from the version the tool picked (asked for, or the newest that fits). The
        // preview with the version list can arrive after the card shows, so this waits for it.
        .onChange(of: reportedPlugin?.selectedVersionID, initial: true) { _, picked in
            if versionID == nil, let picked { versionID = picked }
        }
        .onChange(of: versionID) { _, id in
            Task { await refreshPlugin(for: id) }
        }
    }
}

extension ApprovalCard {
    /// What an MC-Vector server tool does, in words; nil for any other tool.
    /// The option's title in the app's language (Claude and Codex name them in English).
    private func label(_ option: ApprovalRequest.Option) -> String {
        guard let key = Self.optionKey(forTitle: option.title) else { return option.title }
        return t(key, option.title)
    }

    nonisolated static func optionKey(forTitle title: String) -> String? {
        switch title {
        case "Approve": "native.assistant.approval.option.approve"
        case "Approve for session": "native.assistant.approval.option.approveForSession"
        case "Decline": "native.assistant.approval.option.decline"
        case "Stop turn": "native.assistant.approval.option.stopTurn"
        default: nil
        }
    }

    private var serverAction: ServerAction? { ServerAction(toolName: request.title, input: request.toolInput) }

    /// The card's title: what this approval does to what, when the tool said.
    @MainActor private var headline: String {
        switch preview {
        case .fileChange(let change):
            return t("native.assistant.approval.headline.changeFile", "Change {path}", ["path": change.path])
        case .plugin(let plugin):
            switch plugin.action {
            case "remove":
                return t("native.assistant.approval.headline.removePlugin", "Remove {name}", ["name": plugin.name])
            case "update":
                return t(
                    "native.assistant.approval.headline.updatePlugin", "Update {name} to {version}",
                    ["name": plugin.name, "version": plugin.version])
            default:
                return t("native.assistant.approval.headline.installPlugin", "Install {name}", ["name": plugin.name])
            }
        case .serverControl(let control):
            switch control.action {
            case "start": return t("native.assistant.approval.headline.startServer", "Start the server")
            case "stop": return t("native.assistant.approval.headline.stopServer", "Stop the server")
            default: return t("native.assistant.approval.headline.restartServer", "Restart the server")
            }
        case .serverCreation(let creation):
            return t(
                "native.assistant.approval.headline.createServer", "Create the server {name}", ["name": creation.name])
        case .command, .commandPreview:
            return t("native.assistant.approval.headline.runCommand", "Run a console command")
        case .changes(let changes):
            return changes.title
        case .files(let files):
            return files.title
        case .versionChange(let change):
            return t(
                "native.assistant.approval.headline.upgradeServer", "Change the server to {software} {version}",
                ["software": change.softwareAfter, "version": change.versionAfter])
        case nil:
            return serverAction?.title ?? request.headline
        }
    }
}

/// The MC-Vector tools an approval can be for (`mcp__mcvector__<name>` from a CLI, the bare
/// `<name>` from Apple Intelligence, which calls them in the app), in words.
/// Read-only tools are approved without a card by default, but a user can make them ask;
/// then they still say what they read instead of showing the tool's id.
@MainActor
struct ServerAction {
    let title: String
    let explanation: String
    let symbol: String

    /// The MC-Vector tool's own name, or nil for another MCP server's tool.
    static func mcvectorToolName(_ toolName: String) -> Substring? {
        if let range = toolName.range(of: "mcp__mcvector__") { return toolName[range.upperBound...] }
        return toolName.hasPrefix("mcp__") ? nil : toolName[...]
    }

    init?(toolName: String, input: JSONValue?) {
        guard let name = Self.mcvectorToolName(toolName) else { return nil }
        let path = input?["path"]?.string
        let query = input?["query"]?.string
        switch name {
        // Changes
        case "update_server_properties":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.updateProperties.title", "Change server.properties"),
                t(
                    "native.assistant.approval.serverAction.updateProperties.explanation",
                    "The assistant wants to edit the server's settings."),
                "slider.horizontal.3"
            )
        case "write_config_file":
            (title, explanation, symbol) = (
                path.map { t("native.assistant.approval.serverAction.editPath", "Edit {path}", ["path": $0]) }
                    ?? t("native.assistant.approval.serverAction.editConfigurationFile", "Edit a configuration file"),
                t(
                    "native.assistant.approval.serverAction.writeConfigFile.explanation",
                    "The assistant wants to rewrite a file in the server folder."),
                "doc.badge.gearshape"
            )
        case "install_plugin":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.installPlugin.title", "Install a plugin"),
                t(
                    "native.assistant.approval.serverAction.installPlugin.explanation",
                    "The assistant wants to add a plugin to the server's plugins folder."),
                "puzzlepiece.extension"
            )
        case "remove_plugin":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.removePlugin.title", "Remove a plugin"),
                t(
                    "native.assistant.approval.serverAction.removePlugin.explanation",
                    "The assistant wants to delete a plugin from the server."),
                "trash"
            )
        case "restart_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.restartServer.title", "Restart the server"),
                t(
                    "native.assistant.approval.serverAction.restartServer.explanation",
                    "Players online will be disconnected while it restarts."),
                "arrow.clockwise"
            )
        case "stop_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.stopServer.title", "Stop the server"),
                t(
                    "native.assistant.approval.serverAction.stopServer.explanation",
                    "Players online will be disconnected."),
                "stop.circle"
            )
        case "start_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.startServer.title", "Start the server"),
                t(
                    "native.assistant.approval.serverAction.startServer.explanation",
                    "The assistant wants to start the server."),
                "play.circle"
            )
        case "send_command":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.sendCommand.title", "Run a console command"),
                t(
                    "native.assistant.approval.serverAction.sendCommand.explanation",
                    "The assistant wants to send a command to the server console."),
                "terminal"
            )
        case "create_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.createServer.title", "Create a server"),
                t(
                    "native.assistant.approval.serverAction.createServer.explanation",
                    "The assistant wants to create a new Minecraft server."),
                "plus.circle"
            )
        case "update_server_settings":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.updateSettings.title", "Change the server settings"),
                t(
                    "native.assistant.approval.serverAction.updateSettings.explanation",
                    "The assistant wants to change the server's memory, port, Java or startup settings."),
                "gearshape"
            )
        case "update_plugins":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.updatePlugins.title", "Update plugins"),
                t(
                    "native.assistant.approval.serverAction.updatePlugins.explanation",
                    "The assistant wants to update the installed plugins to their newest versions."),
                "arrow.triangle.2.circlepath"
            )
        case "toggle_plugin":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.togglePlugin.title", "Turn a plugin on or off"),
                t(
                    "native.assistant.approval.serverAction.togglePlugin.explanation",
                    "The assistant wants to turn a plugin on or off. It takes effect at the next start."),
                "power"
            )
        case "upgrade_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.upgradeServer.title", "Change the server version"),
                t(
                    "native.assistant.approval.serverAction.upgradeServer.explanation",
                    "The assistant wants to replace the server jar with another version or software."),
                "arrow.up.circle"
            )
        case "clone_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.cloneServer.title", "Duplicate the server"),
                t(
                    "native.assistant.approval.serverAction.cloneServer.explanation",
                    "The assistant wants to make a copy of this server."),
                "plus.square.on.square"
            )
        case "delete_server":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.deleteServer.title", "Delete the server"),
                t(
                    "native.assistant.approval.serverAction.deleteServer.explanation",
                    "The server and its folder will be deleted. This can't be undone."),
                "trash"
            )
        case "update_player_list":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.updatePlayerList.title", "Change a player list"),
                t(
                    "native.assistant.approval.serverAction.updatePlayerList.explanation",
                    "The assistant wants to change the whitelist, operators or bans."),
                "person.crop.circle.badge.checkmark"
            )
        case "create_backup":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.createBackup.title", "Back up the server"),
                t(
                    "native.assistant.approval.serverAction.createBackup.explanation",
                    "The assistant wants to make a backup of the server."),
                "externaldrive.badge.plus"
            )
        case "restore_backup":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.restoreBackup.title", "Restore a backup"),
                t(
                    "native.assistant.approval.serverAction.restoreBackup.explanation",
                    "The server's files will be replaced with the backup."),
                "clock.arrow.circlepath"
            )
        case "create_file_entry":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.createFile.title", "Create a file or folder"),
                t(
                    "native.assistant.approval.serverAction.createFile.explanation",
                    "The assistant wants to add a file or folder in the server folder."),
                "doc.badge.plus"
            )
        case "move_files":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.moveFiles.title", "Move files"),
                t(
                    "native.assistant.approval.serverAction.moveFiles.explanation",
                    "The assistant wants to move files inside the server folder."),
                "folder"
            )
        case "rename_file":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.renameFile.title", "Rename a file"),
                t(
                    "native.assistant.approval.serverAction.renameFile.explanation",
                    "The assistant wants to rename a file in the server folder."),
                "pencil"
            )
        case "trash_files":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.trashFiles.title", "Move files to the Trash"),
                t(
                    "native.assistant.approval.serverAction.trashFiles.explanation",
                    "The files go to the Mac's Trash, where you can put them back."),
                "trash"
            )
        // Reads
        case "get_server_settings":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.readSettings.title", "Read the server settings"),
                t(
                    "native.assistant.approval.serverAction.readSettings.explanation",
                    "The assistant wants to look at the server's memory, port and Java settings. Nothing changes."),
                "eye"
            )
        case "list_plugin_versions":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.listPluginVersions.title", "List a plugin's versions"),
                t(
                    "native.assistant.approval.serverAction.listPluginVersions.explanation",
                    "The assistant wants to see which versions of a plugin exist. Nothing changes."),
                "tag"
            )
        case "list_server_versions":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.listServerVersions.title", "List server versions"),
                t(
                    "native.assistant.approval.serverAction.listServerVersions.explanation",
                    "The assistant wants to see which server versions it could change to. Nothing changes."),
                "list.number"
            )
        case "list_players":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.listPlayers.title", "Read the player lists"),
                t(
                    "native.assistant.approval.serverAction.listPlayers.explanation",
                    "The assistant wants to look at the whitelist, operators and bans. Nothing changes."),
                "person.2"
            )
        case "list_backups":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.listBackups.title", "List backups"),
                t(
                    "native.assistant.approval.serverAction.listBackups.explanation",
                    "The assistant wants to see the server's backups. Nothing changes."),
                "externaldrive"
            )
        case "list_files":
            (title, explanation, symbol) = (
                path.map {
                    t("native.assistant.approval.serverAction.listFilesIn", "List files in {path}", ["path": $0])
                }
                    ?? t("native.assistant.approval.serverAction.listFiles.title", "List files"),
                t(
                    "native.assistant.approval.serverAction.listFiles.explanation",
                    "The assistant wants to see the files in the server folder. Nothing changes."),
                "folder"
            )
        case "get_server_properties":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.readProperties.title", "Read server.properties"),
                t(
                    "native.assistant.approval.serverAction.readProperties.explanation",
                    "The assistant wants to look at the server's settings. Nothing changes."),
                "eye"
            )
        case "read_config_file":
            (title, explanation, symbol) = (
                path.map { t("native.assistant.approval.serverAction.readPath", "Read {path}", ["path": $0]) }
                    ?? t("native.assistant.approval.serverAction.readConfigurationFile", "Read a configuration file"),
                t(
                    "native.assistant.approval.serverAction.readConfigFile.explanation",
                    "The assistant wants to look at a file in the server folder. Nothing changes."),
                "doc.text.magnifyingglass"
            )
        case "search_plugins":
            (title, explanation, symbol) = (
                query.map {
                    t(
                        "native.assistant.approval.serverAction.searchPlugins.query", "Search plugins for “{query}”",
                        ["query": $0])
                }
                    ?? t("native.assistant.approval.serverAction.searchPlugins.title", "Search for plugins"),
                t(
                    "native.assistant.approval.serverAction.searchPlugins.explanation",
                    "The assistant wants to search Modrinth, Hangar and SpigotMC. Nothing is installed."),
                "magnifyingglass"
            )
        case "list_plugins":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.listPlugins.title", "List installed plugins"),
                t(
                    "native.assistant.approval.serverAction.listPlugins.explanation",
                    "The assistant wants to see which plugins the server has. Nothing changes."),
                "list.bullet"
            )
        case "read_recent_logs":
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.readRecentLogs.title", "Read the server log"),
                t(
                    "native.assistant.approval.serverAction.readRecentLogs.explanation",
                    "The assistant wants to read the latest lines of logs/latest.log. Nothing changes."),
                "text.alignleft"
            )
        default:
            let name = String(name).replacingOccurrences(of: "_", with: " ")
            (title, explanation, symbol) = (
                t("native.assistant.approval.serverAction.unknown.title", "Use “{name}”", ["name": name]),
                t(
                    "native.assistant.approval.serverAction.unknown.explanation",
                    "The assistant wants to use an MC-Vector tool."),
                "wrench.and.screwdriver"
            )
        }
    }
}

private struct RequestCardSurface: ViewModifier {
    @AppStorage("performanceMode", store: CaptureRun.defaults ?? .standard) private var performanceMode = false
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if !performanceMode {
            content
                .assistantGlass(.rounded(20), tint: Chrome.warning.opacity(0.1))
                .background {
                    shape
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                        .background(shape.fill(Color(nsColor: .windowBackgroundColor)))
                }
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.warning.opacity(0.25), lineWidth: 1)
                }
        } else {
            content
                .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Chrome.warning.opacity(0.25), lineWidth: 1)
                }
        }
    }
}
