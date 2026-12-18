// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AIAssistantUI
    import GlassKit
    import SwiftUI

    /// The AI assistant's parts with sample data: every approval card, the plugin version list,
    /// the "could not start" screen, the Settings page and the conversation history. No CLI is started.
    struct AssistantSample: View {
        enum Part: String, CaseIterable, Identifiable {
            case mark, cards, versions, failure, settings, history, onDevice
            var id: String { rawValue }
            var title: String {
                switch self {
                case .mark: playgroundText("アイコン", "Mark")
                case .cards: playgroundText("承認カード", "Approval Cards")
                case .versions: playgroundText("版の一覧", "Version List")
                case .failure: playgroundText("開始に失敗", "Could Not Start")
                case .settings: playgroundText("設定ページ", "Settings Page")
                case .history: playgroundText("会話の履歴", "History")
                case .onDevice: playgroundText("Apple Intelligence", "Apple Intelligence")
                }
            }
        }

        /// The part a PLAYGROUND-assistant-<part> capture opens on.
        static var capturePart: Part?

        @State private var part: Part = Self.capturePart ?? .mark
        @State private var detail: ApprovalDetail = .detailed
        @State private var version: String? = "v3"

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                GlassSegmentedPicker(Part.allCases, selection: $part, title: \.title)
                    .fixedSize()
                Group {
                    switch part {
                    case .mark: marks
                    case .cards: cards
                    case .versions: versions
                    case .failure: failure
                    case .settings: AssistantSettingsPane(page: .general)
                    case .history: AssistantHistorySample()
                    case .onDevice: ScrollView { OnDeviceStatusSample() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .assistantGlassFollowsGlassKit()
        }

        /// The mark above a new conversation, in each candidate style, over the title it sits on.
        private var marks: some View {
            HStack(alignment: .top, spacing: 40) {
                ForEach(AssistantMark.Style.allCases) { style in
                    VStack(spacing: 14) {
                        AssistantMark(style: style, size: 56)
                            .frame(height: 64)
                        Text(L10n.t("native.assistant.chat.newThreadTitle.1"))
                            .font(.title3.weight(.semibold))
                        Text(verbatim: Self.markName(style))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 260)
                }
            }
            .padding(.top, 20)
        }

        static func markName(_ style: AssistantMark.Style) -> String {
            switch style {
            case .gradient: playgroundText("1: 記号を色で塗る", "1: Swept symbol")
            case .raised: playgroundText("1b: 色で塗って立体に", "1b: Swept and raised")
            case .glassBadge: playgroundText("2: ガラスの丸に入れる", "2: On a glass badge")
            case .tile: playgroundText("3: 色の角丸に白い記号", "3: White on a swept tile")
            }
        }

        private var cards: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassSegmentedPicker(
                        [ApprovalDetail.standard, .detailed], selection: $detail,
                        title: { L10n.t("native.settings.assistant.approvalDetail.\($0.rawValue)") }
                    )
                    .fixedSize()
                    ForEach(Self.cards, id: \.title) { card in
                        ApprovalPreviewSample(title: card.title, preview: card.preview, detail: detail)
                            .frame(maxWidth: 440)
                    }
                }
                .padding(.bottom, 24)
            }
            .environment(\.assistantPluginVersionPicker) { versions, selection in
                AnyView(
                    PluginVersionList(
                        choices: versions.map(PluginVersionChoice.init(preview:)), selection: selection,
                        maxVisibleRows: 4))
            }
        }

        private var versions: some View {
            PluginVersionList(choices: Self.versionChoices, selection: $version)
                .frame(maxWidth: 420)
        }

        private var failure: some View {
            ContentUnavailableView {
                Label(L10n.t("native.assistant.startFailed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(
                    verbatim: playgroundText(
                        "Claude Code が見つかりません。設定でパスを指定してください。",
                        "Claude Code was not found. Set its path in Settings."))
            } actions: {
                Button(L10n.t("native.assistant.retry")) {}.glassButtonStyle(prominent: true)
                Button(L10n.t("native.assistant.openSettings")) {}.glassButtonStyle()
            }
            .frame(maxWidth: 440)
        }

        // MARK: Sample data

        static let sampleVersions: [PreviewPluginVersion] = [
            PreviewPluginVersion(
                id: "v4", name: "2.22.0-dev", gameVersions: ["1.21.5", "1.21.6"], loaders: ["paper"],
                published: "2026-12-01T09:00:00Z", compatible: false),
            PreviewPluginVersion(
                id: "v3", name: "2.21.0",
                gameVersions: ["1.20.4", "1.20.6", "1.21", "1.21.1", "1.21.4"], loaders: ["paper", "spigot"],
                published: "2026-11-10T09:00:00Z", compatible: true),
            PreviewPluginVersion(
                id: "v2", name: "2.20.1", gameVersions: ["1.20.4", "1.20.6"], loaders: ["spigot", "bukkit"],
                published: "2026-06-02T09:00:00Z", compatible: false),
        ]

        static let versionChoices = sampleVersions.map(PluginVersionChoice.init(preview:))

        static let cards: [(title: String, preview: ApprovalPreview)] = [
            (
                playgroundText("EssentialsX をインストール", "Install EssentialsX"),
                .plugin(
                    PreviewPlugin(
                        action: "install", name: "EssentialsX", version: "2.21.0", source: "modrinth",
                        projectURL: "https://modrinth.com/plugin/essentialsx", downloadURL: "",
                        destination: "plugins/EssentialsX-2.21.0.jar", gameVersions: ["1.20.4", "1.21.4"],
                        description: "The essential plugin suite for Minecraft servers.", iconURL: "",
                        downloads: 974_000, dependencies: [PreviewPluginDependency(name: "Vault", required: false)],
                        versions: sampleVersions, selectedVersionID: "v3"))
            ),
            (
                playgroundText("サーバー設定の変更", "Change the server settings"),
                .changes(
                    PreviewChanges(
                        title: "Change the server settings",
                        rows: [
                            PreviewChangeRow(label: "Memory", before: "2048 MB", after: "4096 MB"),
                            PreviewChangeRow(label: "Port", before: "25565", after: "25566"),
                        ]))
            ),
            (
                playgroundText("バックアップの復元", "Restore a backup"),
                .changes(
                    PreviewChanges(
                        title: "Restore a backup",
                        rows: [
                            PreviewChangeRow(label: "Backup", after: "before-update-2026-12-09"),
                            PreviewChangeRow(label: "Made", after: "2026-12-09 21:14"),
                        ],
                        offersBackupFirst: true, danger: true))
            ),
            (
                playgroundText("サーバーの版の変更", "Change the server version"),
                .versionChange(
                    PreviewVersionChange(
                        softwareBefore: "Paper", softwareAfter: "Paper", versionBefore: "1.21.1",
                        versionAfter: "1.21.4", requiredJava: "Java 21",
                        warnings: ["Plugins built for 1.21.1 may need updates."],
                        offersBackupFirst: true, danger: true))
            ),
            (
                playgroundText("ゴミ箱に入れる", "Move to the Trash"),
                .files(
                    PreviewFiles(
                        title: "Move 3 files to the Trash",
                        entries: [
                            PreviewFileEntry(path: "logs/2026-11-01-1.log.gz", isDirectory: false, bytes: 182_000),
                            PreviewFileEntry(path: "logs/2026-11-02-1.log.gz", isDirectory: false, bytes: 96_000),
                            PreviewFileEntry(path: "crash-reports", isDirectory: true, bytes: 1_200_000),
                        ],
                        totalBytes: 1_478_000, danger: true))
            ),
            (
                playgroundText("再起動", "Restart"),
                .serverControl(PreviewServerControl(action: "restart", onlinePlayers: 3))
            ),
            (
                playgroundText("サーバーの作成", "Create a server"),
                .serverCreation(
                    PreviewServerCreation(
                        name: "Survival", software: "Paper", version: "1.21.4", memoryMB: 4096, port: 25565))
            ),
            (
                playgroundText("コマンド", "Command"),
                .command("whitelist add Steve")
            ),
        ]
    }
#endif
