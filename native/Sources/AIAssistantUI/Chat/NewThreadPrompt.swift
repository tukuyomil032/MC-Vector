import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localize the animated empty-thread prompt; remove project selection and GitHub clone UI; server-assistant wording; the Apple Intelligence mark in the style chosen in Settings; a title picked per conversation from several. Not the original Droppy Code.
import AppKit
import SwiftUI

/// What a thread shows before its first message: the assistant's mark and a simple prompt.
@available(macOS 26, *)
struct NewThreadPrompt: View {
    /// The conversation; it picks the title, so reopening it shows the same one.
    let threadID: UUID
    /// No server yet: the conversation is for making one.
    let forNewServer: Bool

    @Environment(AppModel.self) private var model
    @State private var isVisible = false

    /// English titles by key; the app's catalog has their translations.
    nonisolated static let serverTitles: [(key: String, english: String)] = [
        ("native.assistant.chat.newThreadTitle.1", "What should this server become?"),
        ("native.assistant.chat.newThreadTitle.2", "What shall we tune today?"),
        ("native.assistant.chat.newThreadTitle.3", "Add a new way to play?"),
        ("native.assistant.chat.newThreadTitle.4", "What would make this world better?"),
        ("native.assistant.chat.newThreadTitle.5", "Anything bothering you about this server?"),
        ("native.assistant.chat.newThreadTitle.6", "Which plugin are you looking for?"),
        ("native.assistant.chat.newThreadTitle.7", "Let's set up this server together."),
        ("native.assistant.chat.newThreadTitle.8", "What should we change first?"),
    ]
    nonisolated static let newServerTitles: [(key: String, english: String)] = [
        ("native.assistant.chat.newServerTitle.1", "What kind of server do you want?"),
        ("native.assistant.chat.newServerTitle.2", "Who will play on it?"),
        ("native.assistant.chat.newServerTitle.3", "Let's make a new server."),
        ("native.assistant.chat.newServerTitle.4", "Survival, creative, or something else?"),
    ]

    /// The same title every time a conversation opens: picked from its ID, not at random per view.
    nonisolated static func titleIndex(for threadID: UUID, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let sum = withUnsafeBytes(of: threadID.uuid) { bytes in bytes.reduce(0) { ($0 &* 31) &+ Int($1) } }
        return abs(sum) % count
    }

    private var title: String {
        let titles = forNewServer ? Self.newServerTitles : Self.serverTitles
        let pick = titles[Self.titleIndex(for: threadID, count: titles.count)]
        return t(pick.key, pick.english)
    }

    var body: some View {
        VStack(spacing: 26) {
            AssistantMark(style: model.settings.markStyle, size: 64)
                .frame(width: 72, height: 72)
            VStack(spacing: 10) {
                Text(verbatim: title)
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Chrome.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(
                    verbatim: t(
                        "native.assistant.chat.newThreadDescription",
                        "Talk through a world, settings or plugins. Nothing changes until you approve it.")
                )
                .font(.callout)
                .foregroundStyle(Chrome.secondaryText)
                .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(isVisible ? 1 : 0)
        .scaleEffect(isVisible ? 1 : 0.97)
        .onAppear {
            withAnimation(.easeOut(duration: 0.3)) { isVisible = true }
        }
    }
}
