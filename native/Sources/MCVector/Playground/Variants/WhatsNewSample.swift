// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// Opens the new features the way an update does, with the tour's recordings. With the argument
    /// `-whatsNew.films <folder>` it shows whats-new.json with the recordings in that folder.
    struct WhatsNewSample: View {
        let state: PlaygroundState
        @State private var window = WhatsNewWindow()

        var body: some View {
            Button(playgroundText("開く", "Open"), systemImage: "play.rectangle.fill", action: open)
                .glassButtonStyle(prominent: true)
                .controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: state.whatsNewRun, initial: true) { _, run in
                    guard run > 0 else { return }
                    // The Playground's window is on screen first.
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        open()
                    }
                }
                .onDisappear { window.close() }
        }

        private func open() {
            let playground = NSApp.windows.first {
                $0.isVisible && $0.identifier?.rawValue.hasPrefix(PlaygroundWindow.windowID) == true
            }
            window.present(
                version: "1.0.0", items: Self.draft ?? Self.items,
                changes: URL(string: "https://github.com/tukuyomil032/MC-Vector/releases"), over: playground)
        }

        /// The words as they are, before the recordings are published. Only what is recorded so far.
        private static var draft: [WhatsNewItem]? {
            struct Words: Decodable {
                let title: String
                let text: String
            }
            struct Feature: Decodable {
                let id: String
                let en: Words
                let ja: Words
            }
            struct Release: Decodable { let features: [Feature] }
            struct File: Decodable { let releases: [Release] }
            guard let folder = UserDefaults.standard.string(forKey: "whatsNew.films"),
                let url = Bundle.main.url(forResource: "whats-new", withExtension: "json"),
                let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)),
                let release = file.releases.first
            else { return nil }
            return release.features.compactMap { feature in
                let video = URL(filePath: folder).appending(path: "\(feature.id)-\(L10n.language).mp4")
                guard FileManager.default.fileExists(atPath: video.path) else { return nil }
                let words = L10n.language == "ja" ? feature.ja : feature.en
                return WhatsNewItem(id: feature.id, title: words.title, text: words.text, video: video)
            }
        }

        private static var items: [WhatsNewItem] {
            [
                item(
                    .files, playgroundText("新しいファイル画面", "A new file browser"),
                    playgroundText(
                        "4つの表示とクイックルックで、Finderと同じように扱えます。", "Four views and Quick Look, just as in Finder.")),
                item(
                    .plugins, playgroundText("3つのサイトをまとめて検索", "One search, three sites"),
                    playgroundText(
                        "Modrinth、Hangar、SpigotMCから、押すだけで入れられます。",
                        "Install from Modrinth, Hangar and SpigotMC with a click.")),
                item(
                    .backups, playgroundText("見やすくなったバックアップ", "Clearer backups"),
                    playgroundText("進み具合と履歴を、ひとつの画面で確かめられます。", "Follow the progress and the history in one place.")),
                item(
                    .assistant, playgroundText("AIアシスタント", "AI assistant"),
                    playgroundText(
                        "やりたいことを書くだけ。変更の前には必ず確認します。",
                        "Say what you need. It always asks before it changes anything.")),
            ].compactMap(\.self)
        }

        private static func item(_ page: TourPage, _ title: String, _ text: String) -> WhatsNewItem? {
            page.video(language: L10n.language).map {
                WhatsNewItem(id: page.rawValue, title: title, text: text, video: $0)
            }
        }
    }
#endif
