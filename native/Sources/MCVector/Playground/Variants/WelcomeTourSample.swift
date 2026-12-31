// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The welcome tour as built so far, over the real desktop. Its settings are not saved here.
    struct WelcomeTourSample: View {
        @State private var stage = DesktopStage()

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                Button(playgroundText("全画面で始める", "Start Over the Desktop"), systemImage: "play.rectangle.fill") {
                    stage.present(
                        onEscape: { stage.dismiss() },
                        view: { WelcomeTourPages(playsFilm: true) { stage.dismiss() } })
                }
                .glassButtonStyle(prominent: true)
                .controlSize(.large)
                Text(
                    playgroundText(
                        "ここで変えた設定は保存しません。",
                        "Settings changed here are not saved."
                    )
                )
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onDisappear { stage.dismiss() }
        }
    }

    /// Every page, with settings that are forgotten afterwards.
    struct WelcomeTourPages: View {
        let playsFilm: Bool
        let glow: EdgeGlow
        let haptics: TourHaptics
        let onClose: () -> Void
        @State private var flow: TourFlow
        @State private var preferences = TourPreferences(store: nil)
        /// The language to go back to: trying the tour must not change the app's.
        @State private var language = L10n.language

        init(
            startsAt page: TourPage = .welcome, playsFilm: Bool = false, glow: EdgeGlow = EdgeGlow(),
            haptics: TourHaptics = TourHaptics(), onClose: @escaping () -> Void
        ) {
            self.playsFilm = playsFilm
            self.glow = glow
            self.haptics = haptics
            self.onClose = onClose
            _flow = State(initialValue: TourFlow(page: page))
        }

        var body: some View {
            WelcomeTourView(
                flow: flow, preferences: preferences, playsFilm: playsFilm, onFinish: onClose, onSkip: onClose,
                onClose: onClose
            )
            .modifier(TourReactions(flow: flow, preferences: preferences, glow: glow, haptics: haptics))
            .onDisappear { L10n.configure(locale: language) }
        }
    }
#endif
