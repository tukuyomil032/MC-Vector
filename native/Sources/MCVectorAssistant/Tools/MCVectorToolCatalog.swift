// SPDX-License-Identifier: GPL-3.0-or-later
import AIAssistantCore

/// Public tool metadata for the assistant permissions settings.
public enum MCVectorToolCatalog {
    public struct Tool: Identifiable, Sendable, Equatable {
        public let id: String
        public var defaultPermission: ToolPermission { .defaultPermission(for: id) }
        /// The string catalog key has English and Japanese translations.
        public var titleKey: String { "native.assistant.tool." + id }
        public init(_ id: String) { self.id = id }
    }
    public struct Group: Identifiable, Sendable, Equatable {
        public let id: String
        public let titleKey: String
        public let tools: [Tool]
    }
    public static let groups: [Group] = [
        Group(
            id: "properties", titleKey: "native.assistant.group.properties",
            tools: [
                "get_server_properties", "read_config_file", "update_server_properties",
                "write_config_file", "get_server_settings", "update_server_settings",
            ].map(Tool.init)),
        Group(
            id: "plugins", titleKey: "native.assistant.group.plugins",
            tools: [
                "search_plugins", "list_plugins", "list_plugin_versions", "install_plugin",
                "remove_plugin", "update_plugins", "toggle_plugin",
            ].map(Tool.init)),
        Group(
            id: "server", titleKey: "native.assistant.group.server",
            tools: [
                "get_server_status", "read_recent_logs", "start_server", "stop_server",
                "restart_server", "send_command", "create_server", "list_server_versions",
                "upgrade_server", "clone_server", "delete_server",
            ].map(Tool.init)),
        Group(
            id: "players", titleKey: "native.assistant.group.players",
            tools: ["list_players", "update_player_list"].map(Tool.init)),
        Group(
            id: "backups", titleKey: "native.assistant.group.backups",
            tools: ["list_backups", "create_backup", "restore_backup"].map(Tool.init)),
        Group(
            id: "files", titleKey: "native.assistant.group.files",
            tools: ["list_files", "create_file_entry", "move_files", "rename_file", "trash_files"].map(Tool.init)),
    ]
}
