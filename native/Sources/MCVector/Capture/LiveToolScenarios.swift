// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation

    enum LiveToolScenarios {
        enum Binding {
            case fixture
            case unbound
            case clonedServer
        }

        struct Step {
            let id: String
            let tool: String
            let prompt: String
            let prerequisites: [String]
            let prepareRestore: Bool
            var isSetup = false

            init(
                _ tool: String, _ prompt: String, id: String? = nil, after prerequisites: [String] = [],
                prepareRestore: Bool = false
            ) {
                self.id = id ?? tool
                self.tool = tool
                self.prompt = prompt
                self.prerequisites = prerequisites
                self.prepareRestore = prepareRestore
            }
        }

        struct Group {
            let id: String
            let binding: Binding
            let steps: [Step]

            init(_ id: String, binding: Binding = .fixture, _ steps: [Step]) {
                self.id = id
                self.binding = binding
                self.steps = steps
            }
        }

        static let createdServerName = "LiveToolsServer"
        static let clonedServerName = "LiveToolsClone"
        static let backupName = "LiveToolsBackup.zip"

        static let appleTools: Set<String> = [
            "get_server_status", "read_recent_logs", "list_players", "list_plugins", "list_backups",
            "start_server", "stop_server", "restart_server", "create_backup",
        ]

        static let all: [Group] = [
            Group(
                "settings",
                [
                    Step("get_server_properties", "server.properties の現在の設定を見せてください。"),
                    Step("update_server_properties", "server.properties の motd を LiveTools に変更してください。"),
                    Step("read_config_file", "config/paper.yml の内容を読んでください。"),
                    Step(
                        "write_config_file",
                        "config/paper.yml の settings 内の view-distance を 12 に変更してください。ほかの設定はそのままにしてください。"),
                    Step("get_server_settings", "このサーバーに割り当てられているメモリと、起動時の設定を確認してください。"),
                    Step("update_server_settings", "このサーバーに割り当てるメモリを 3072 MB に変更してください。"),
                ]),
            Group(
                "files",
                [
                    Step("list_files", "このサーバーの一番上の階層にあるファイルとフォルダを一覧にしてください。"),
                    Step("create_file_entry", "サーバーの一番上の階層に live フォルダを作成してください。", id: "create-live-directory"),
                    Step(
                        "create_file_entry", "live フォルダに空の note.txt を作成してください。", id: "create-note-file",
                        after: ["create-live-directory"]),
                    Step("rename_file", "live/note.txt のファイル名を memo.txt に変更してください。", after: ["create-note-file"]),
                    Step("move_files", "live/memo.txt を config フォルダに移動してください。", after: ["rename_file"]),
                    Step("trash_files", "config/memo.txt をゴミ箱に移してください。", after: ["move_files"]),
                ]),
            Group(
                "runtime",
                [
                    Step("get_server_status", "このサーバーが稼働中かどうか確認してください。"),
                    Step("start_server", "このサーバーを起動してください。"),
                    Step("send_command", "サーバーのコンソールで list コマンドを実行してください。", after: ["start_server"]),
                    Step("read_recent_logs", "サーバーのコンソールログの直近 20 行を読んでください。", after: ["start_server"]),
                    Step("restart_server", "稼働中のこのサーバーを再起動してください。", after: ["start_server"]),
                    Step("stop_server", "このサーバーを停止してください。", after: ["start_server"]),
                ]),
            Group(
                "players",
                [
                    Step("list_players", "ホワイトリスト、管理者、アクセス禁止のプレイヤーと IP アドレスの一覧を確認してください。"),
                    Step("update_player_list", "LiveTester をこのサーバーのホワイトリストに追加してください。"),
                ]),
            Group(
                "backups",
                [
                    Step("create_backup", "\(backupName) という名前で、このサーバーのバックアップを作成してください。"),
                    Step("list_backups", "このサーバーのバックアップを一覧にしてください。", after: ["create_backup"]),
                    Step(
                        "restore_backup", "\(backupName) からこのサーバーのファイルを復元してください。",
                        after: ["create_backup"], prepareRestore: true),
                ]),
            Group(
                "plugins",
                [
                    Step("search_plugins", "この Paper サーバーで使える LuckPerms を Modrinth で検索してください。"),
                    Step(
                        "list_plugin_versions", "検索で見つけた LuckPerms の配布バージョンを一覧にしてください。",
                        after: ["search_plugins"]),
                    Step(
                        "install_plugin",
                        "一覧にある、この Paper サーバーに対応した LuckPerms の正式版のうち、最新の一つ前の版をインストールしてください。",
                        after: ["list_plugin_versions"]),
                    Step("list_plugins", "このサーバーにインストール済みのプラグインを一覧にしてください。"),
                    Step(
                        "update_plugins", "LuckPerms を最新版にするため、このサーバーのプラグインを更新できるものはまとめて更新してください（古い版はこの確認のために入れたものです）。",
                        after: ["install_plugin"]),
                    Step("toggle_plugin", "インストール済みの LuckPerms を無効にしてください。", after: ["install_plugin"]),
                    Step(
                        "remove_plugin", "このサーバーからインストール済みの LuckPerms を削除してください。",
                        after: ["install_plugin"]),
                ]),
            Group(
                "server-management",
                [
                    Step("list_server_versions", "このサーバーを変更できる Paper のバージョンを一覧にしてください。"),
                    Step("clone_server", "このサーバーを複製して、新しいサーバーの名前を \(clonedServerName) にしてください。"),
                    Step(
                        "upgrade_server", "直前に一覧したバージョン候補のうち、現在より新しいPaperの候補を選んで、このサーバーをアップグレードしてください。",
                        after: ["list_server_versions"]),
                ]),
            Group(
                "server-create", binding: .unbound,
                [
                    Step(
                        "create_server",
                        "Paper 1.21.10 の新しいサーバーを \(createdServerName) という名前で作成してください。ポートは 25631 にしてください。")
                ]),
            Group(
                "server-delete", binding: .clonedServer,
                [
                    Step("delete_server", "この会話の対象になっている \(clonedServerName) を削除してください。", after: ["clone_server"])
                ]),
        ]

        /// Limits requested steps, then adds only their transitive prerequisites in definition order.
        /// Dependencies can cross groups when the provider requires a different server binding.
        static func selected(
            tools: Set<String>?, groups: Set<String>?, available: Set<String>?
        ) -> [Group] {
            let eligible = all.flatMap(\.steps).filter { available?.contains($0.tool) ?? true }
            let byID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
            let requested = Set(
                all.filter { groups?.contains($0.id) ?? true }
                    .flatMap(\.steps)
                    .filter { byID[$0.id] != nil && (tools?.contains($0.tool) ?? true) }
                    .map(\.id))
            var included = requested
            var pending = Array(requested)
            while let id = pending.popLast() {
                for prerequisite in byID[id]?.prerequisites ?? []
                where byID[prerequisite] != nil && included.insert(prerequisite).inserted {
                    pending.append(prerequisite)
                }
            }
            return all.compactMap { group in
                let steps = group.steps.compactMap { step -> Step? in
                    guard included.contains(step.id) else { return nil }
                    var step = step
                    step.isSetup = !requested.contains(step.id)
                    return step
                }
                return steps.isEmpty ? nil : Group(group.id, binding: group.binding, steps)
            }
        }
    }
#endif
