// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    extension TourGlowStyle: PlaygroundVariant {
        var title: String { "\((Self.allCases.firstIndex(of: self) ?? 0) + 1) \(name)" }

        private var name: String {
            switch self {
            case .calm: playgroundText("静かな縁", "Calm")
            case .breath: playgroundText("呼吸", "Breath")
            case .waves: playgroundText("波打ち", "Waves")
            case .bulge: playgroundText("ぼわっと", "Bulge")
            case .flow: playgroundText("流れ", "Flow")
            case .push: playgroundText("押した所から", "From the Button")
            case .beat: playgroundText("鼓動", "Heartbeat")
            case .lap: playgroundText("ひと筆", "One Stroke")
            case .grow: playgroundText("育つ光", "Growing")
            case .fire: playgroundText("炎", "Fire")
            }
        }

        var summary: String {
            switch self {
            case .calm: playgroundText("細くきれいな線。操作で少し明るくなる", "A thin clean line that brightens a little")
            case .breath: playgroundText("太さがゆっくり増減し、操作で一息大きくなる", "Slowly widens and narrows; swells when used")
            case .waves: playgroundText("いつも縁がゆらぎ、操作で強まる", "The edge always ripples, more when used")
            case .bulge:
                playgroundText("普段は静か。操作で縁が内側へふくらんで戻る", "Quiet, then bulges inward and settles when used")
            case .flow: playgroundText("進む向きに、光の波が画面を横切る", "A wave of light crosses in the direction you go")
            case .push: playgroundText("ボタンのある下の縁から、光が広がる", "Light spreads from the lower edge, where the button is")
            case .beat: playgroundText("操作のたびに、太さが2回脈打つ", "Beats twice each time")
            case .lap: playgroundText("新しい色が、下から縁を一周して塗り替わる", "The new colors paint their way around from below")
            case .grow: playgroundText("進むほど太く、ゆらぎも強くなる", "Wider and wilder with every page")
            case .fire:
                playgroundText("Aurora標準の燃え上がり。続けて押すと色が飛ぶ", "Aurora's own burst; its colors jump when pressed again")
            }
        }
    }

    /// Ten ways the light around the screen can behave, side by side, alone or over the real tour.
    struct EdgeGlowSample: View {
        @Bindable var state: PlaygroundState
        @State private var page = TourPage.welcome
        @State private var showsAll = true

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    button("設定を変える", "Change a Setting", "switch.2") { react(.setting) }
                    button("戻る", "Back", "chevron.left") { step(-1) }.disabled(page == .welcome)
                    button("次へ", "Next", "chevron.right") { step(1) }.disabled(page == .ready)
                    button("アイコンの合体", "Icons Merge", "circle.hexagongrid.fill") { merge() }
                    Spacer()
                    Text("\((TourPage.allCases.firstIndex(of: page) ?? 0) + 1) / \(TourPage.allCases.count)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                    Toggle(playgroundText("全部並べる", "Show All"), isOn: $showsAll).toggleStyle(.switch)
                }
                if showsAll { grid } else { single }
                tuning
                TourTryout(state: state)
            }
            .task(id: state.autoplayRun) { await autoplay() }
        }

        private var grid: some View {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(state.tourGlows, id: \.style) { glow in
                    Button {
                        state.glowStyle = glow.style
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            EdgeGlowScreen(glow: glow, radius: state.glowRadius * 0.3)
                                .aspectRatio(1.6, contentMode: .fit)
                            Text(glow.style.title)
                                .font(.callout.weight(state.glowStyle == glow.style ? .bold : .regular))
                                .foregroundStyle(state.glowStyle == glow.style ? Color.accentColor : .primary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(glow.style.summary)
                }
            }
        }

        private var single: some View {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(TourGlowStyle.allCases) { style in
                        Button(style.title) { state.glowStyle = style }
                            .buttonStyle(.plain)
                            .fontWeight(state.glowStyle == style ? .bold : .regular)
                            .foregroundStyle(state.glowStyle == style ? Color.accentColor : .primary)
                    }
                }
                .frame(width: 130, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    EdgeGlowScreen(glow: state.tourGlow, radius: state.glowRadius * 0.5)
                        .aspectRatio(1.6, contentMode: .fit)
                    Text(state.glowStyle.summary).font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: 430, alignment: .top)
        }

        private var tuning: some View {
            HStack(spacing: 18) {
                slider("強さ", "Strength", $state.glowTuning.strength, 0.3...2)
                slider("太さ", "Width", $state.glowTuning.width, 0.4...2.5)
                slider("ゆがみ", "Distortion", $state.glowTuning.distortion, 0...2.5)
                slider("角の丸み", "Corners", $state.glowRadius, 0...80)
                Picker(playgroundText("色づき方", "Coloring"), selection: $state.glowColoring) {
                    Text(playgroundText("一定", "Even")).tag(EdgeGlow.Coloring.even)
                    Text(playgroundText("後半で一気に", "Mostly Late")).tag(EdgeGlow.Coloring.late)
                }
                .fixedSize()
            }
            .font(.callout)
        }

        private func slider(
            _ ja: String, _ en: String, _ value: Binding<Double>, _ range: ClosedRange<Double>
        ) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    "\(playgroundText(ja, en)) \(value.wrappedValue, specifier: range.upperBound > 10 ? "%.0f" : "%.1f")"
                )
                .monospacedDigit()
                Slider(value: value, in: range).controlSize(.small)
            }
        }

        private func button(
            _ ja: String, _ en: String, _ symbol: String, action: @escaping () -> Void
        ) -> some View {
            Button(playgroundText(ja, en), systemImage: symbol, action: action).glassButtonStyle()
        }

        // MARK: Events

        private func react(_ event: TourGlowEvent, after delay: Double = 0) {
            for glow in state.tourGlows { glow.react(to: event, after: delay) }
        }

        private func go(to page: TourPage) {
            withAnimation(Motion.snappy) { self.page = page }
            for glow in state.tourGlows { glow.go(to: TourGlowPalette.progress(of: page, hasAI: true)) }
        }

        private func step(_ way: Int) {
            let pages = TourPage.allCases
            guard let index = pages.firstIndex(of: page), pages.indices.contains(index + way) else { return }
            react(way > 0 ? .next : .back)
            go(to: pages[index + way])
        }

        private func merge() {
            go(to: .ready)
            react(.merge, after: TourGlowMotion.buildUp)
            // Aurora's own burst cannot build up; it comes at the moment itself.
            Task {
                try? await Task.sleep(for: .seconds(TourGlowMotion.buildUp))
                state.tourGlows.first { $0.style == .fire }?.burster.fire()
            }
        }

        private func autoplay() async {
            guard state.autoplayRun > 0 else { return }
            let wait = { (seconds: Double) in try? await Task.sleep(for: .seconds(seconds)) }
            for _ in 0..<state.autoplayRepeats where !Task.isCancelled {
                go(to: .welcome)
                await wait(1.6)
                react(.setting)
                await wait(1.4)
                while page != .ready, !Task.isCancelled {
                    step(1)
                    await wait(page == .server || page == .files ? 1.8 : 0.9)
                }
                await wait(0.8)
                merge()
                await wait(3)
            }
        }
    }

    /// A small dark screen with the light around it.
    private struct EdgeGlowScreen: View {
        let glow: EdgeGlow
        let radius: CGFloat

        var body: some View {
            ZStack {
                Color(red: 0.012, green: 0.016, blue: 0.045)
                TourEdgeGlow(glow: glow, cornerRadius: radius)
            }
            .clipShape(.rect(cornerRadius: max(radius, 4)))
        }
    }

    /// Starts the real tour over the desktop, with the chosen light and taps.
    struct TourTryout: View {
        let state: PlaygroundState
        @State private var stage = DesktopStage()

        var body: some View {
            HStack(spacing: 12) {
                Button(playgroundText("本物のツアーで試す", "Try in the Real Tour"), systemImage: "play.rectangle.fill") {
                    start(playsFilm: false)
                }
                .glassButtonStyle(prominent: true)
                Button(playgroundText("最初の映像から", "With the Opening Film")) { start(playsFilm: true) }
                    .glassButtonStyle()
                Text(
                    playgroundText(
                        "\(state.glowStyle.title) と、今の触覚の設定で始まります。",
                        "Starts with \(state.glowStyle.title) and the current taps.")
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .onDisappear { stage.dismiss() }
        }

        private func start(playsFilm: Bool) {
            let glow = EdgeGlow(style: state.glowStyle)
            glow.tuning = state.glowTuning
            glow.coloring = state.glowColoring
            let haptics = state.tourHaptics
            stage.present(
                onEscape: { stage.dismiss() }, edge: AnyView(TourEdgeGlow(glow: glow, cornerRadius: state.glowRadius)),
                view: { WelcomeTourPages(playsFilm: playsFilm, glow: glow, haptics: haptics) { stage.dismiss() } })
        }
    }
#endif
