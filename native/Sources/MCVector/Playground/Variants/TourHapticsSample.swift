// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    extension TourHapticMoment {
        fileprivate var title: String {
            switch self {
            case .setting: playgroundText("設定を変えた", "Setting changed")
            case .next: playgroundText("「次へ」を押した", "Next pressed")
            case .arrival: playgroundText("次の画面が収まった", "Page came to rest")
            case .gathering: playgroundText("アイコンが集まる(連打)", "Icons gather (run)")
            case .merge: playgroundText("合体した瞬間", "Icons merged")
            case .takeoff: playgroundText("跳ねる", "Icon jumps")
            case .landing: playgroundText("着地する", "Icon lands")
            }
        }
    }

    /// Which tap belongs to which moment, to be felt on a trackpad.
    struct TourHapticsSample: View {
        @Bindable var state: PlaygroundState
        @State private var gathering = 0
        @State private var flight = Date.distantPast
        @State private var preferences = TourPreferences(store: nil)

        private static let landing = TourLanding(
            icon: CGRect(x: 205, y: 40, width: 50, height: 50), window: CGRect(x: 30, y: 10, width: 400, height: 220))

        var body: some View {
            @Bindable var haptics = state.tourHaptics
            VStack(alignment: .leading, spacing: 14) {
                Text(
                    playgroundText(
                        "トラックパッドに指を置いたまま試してください。指が離れていると鳴りません。",
                        "Keep a finger on the trackpad: macOS plays nothing without one.")
                )
                .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 28) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        ForEach(TourHapticMoment.allCases) { moment in
                            GridRow {
                                Text(moment.title)
                                Picker("", selection: kind(of: moment)) {
                                    ForEach(TourHapticKind.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .fixedSize()
                                Button(playgroundText("1回", "Once")) { haptics.tap(moment) }.glassButtonStyle()
                            }
                        }
                        GridRow {
                            Text(
                                playgroundText(
                                    "連打の回数 \(haptics.score.gatheringTaps)",
                                    "Taps in the run \(haptics.score.gatheringTaps)")
                            )
                            .monospacedDigit()
                            Slider(
                                value: Binding(
                                    get: { Double(haptics.score.gatheringTaps) },
                                    set: { haptics.score.gatheringTaps = Int($0) }), in: 6...40, step: 1
                            )
                            .frame(width: 150)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        preview
                        HStack {
                            Button(playgroundText("集まって合体", "Gather and Merge")) {
                                flight = .distantPast
                                gathering += 1
                                haptics.play(
                                    haptics.score.gathering,
                                    after: TourGathering.merge - TourHapticScore.gatheringDuration)
                            }
                            Button(playgroundText("跳ねて着地", "Jump and Land")) {
                                flight = .now
                                haptics.play(haptics.score.flight)
                            }
                        }
                        .glassButtonStyle(prominent: true)
                    }
                }
                TourTryout(state: state)
            }
        }

        private var preview: some View {
            ZStack {
                Color(red: 0.012, green: 0.016, blue: 0.045)
                if flight > .distantPast {
                    TourFlyingIcon(
                        ending: TourEnding(from: CGPoint(x: 230, y: 120), size: 110, to: Self.landing), start: flight
                    )
                    .id(flight)
                } else {
                    TourGathering(preferences: preferences).scaleEffect(0.42).id(gathering)
                }
            }
            .frame(width: 460, height: 260)
            .clipShape(.rect(cornerRadius: 12))
        }

        private func kind(of moment: TourHapticMoment) -> Binding<TourHapticKind> {
            Binding(
                get: { state.tourHaptics.score.kind(moment) },
                set: {
                    state.tourHaptics.score.kinds[moment] = $0
                    state.tourHaptics.tap(moment)
                })
        }
    }
#endif
