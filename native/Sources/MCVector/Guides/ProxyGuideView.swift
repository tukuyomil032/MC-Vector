// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// The Proxy Network setup guide: five scenes, each a moving drawing over its steps.
struct ProxyHelpView: View {
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(\.openURL) private var openURL
    @State private var playback = ProxyGuidePlayback()
    /// The line the drawing is on.
    @State private var activeLine: Int?

    #if DEBUG
        /// Capture tooling: the scene to open with, resting on its still picture.
        static var captureScene: ProxyGuideScene?
        /// Capture tooling: goes through the scenes by itself; the first one repeats once.
        static var captureTour = false
    #endif

    private var scene: ProxyGuideScene { playback.scene }

    var body: some View {
        VStack(spacing: 0) {
            stage
                .overlay(alignment: .topLeading) { backButton }
                .overlay(alignment: .bottomTrailing) { playButton }
            Divider()
            ScrollView {
                pageContent
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                    .frame(maxWidth: 1_060, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .id(scene)
            .transition(.motionFade)
            Divider()
            footer
        }
        .onAppear(perform: start)
        #if DEBUG
            .task {
                guard Self.captureTour else { return }
                Self.captureTour = false
                playback.rest(on: .overview, at: 0)
                try? await Task.sleep(for: .seconds(4))
                for scene in ProxyGuideScene.allCases {
                    show(scene)
                    let pause = scene == .overview ? ProxyGuidePlayback.rest + 3 : 1
                    try? await Task.sleep(for: .seconds(scene.duration + pause))
                }
            }
        #endif
    }

    // MARK: Drawing

    private var stage: some View {
        TimelineView(.animation(paused: !playback.isPlaying)) { context in
            let date = playback.isPlaying ? context.date : .now
            let time = playback.time(at: date)
            let rewound = playback.rewound(at: date)
            ZStack {
                // The end fades off the start, which is whole below it: two half-clear
                // pictures would darken the tiles they share.
                if rewound > 0 {
                    ScaledStage(frame: ProxyGuideTimeline.frame(scene, at: scene.repeatStart))
                }
                ScaledStage(frame: ProxyGuideTimeline.frame(scene, at: time))
                    .compositingGroup()
                    .opacity(1 - rewound)
            }
            .onChange(of: playback.isPlaying ? scene.activeLine(at: time) : nil, initial: true) { _, line in
                withAnimation(Motion.standard) { activeLine = line }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
    }

    private var backButton: some View {
        Button {
            app.returnToPreviousView()
        } label: {
            Label(L10n.t("common.back"), systemImage: "arrow.left")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    /// Something that keeps moving beside text needs a way to stop it.
    @ViewBuilder
    private var playButton: some View {
        if !Motion.isReduced {
            let title = L10n.t(playback.isPlaying ? "proxyGuide.pause" : "proxyGuide.play")
            Button {
                if playback.isPlaying { playback.pause(at: .now) } else { playback.play(at: .now) }
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help(title)
            .accessibilityLabel(title)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
    }

    // MARK: Words

    private var pageContent: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 28) {
                words.frame(minWidth: 380, idealWidth: 380, maxWidth: .infinity, alignment: .topLeading)
                if !scene.page.files.isEmpty { files.frame(width: 380) }
            }
            VStack(alignment: .leading, spacing: 20) {
                words
                files
            }
        }
    }

    private var words: some View {
        let page = scene.page
        return VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t(page.titleKey)).font(.title2.weight(.semibold))
            ForEach(Array(page.lineKeys.enumerated()), id: \.offset) { index, key in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: page.isNumbered ? "\(index + 1)" : "•")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(activeLine == index ? Color.accentColor : .secondary)
                    Text(L10n.t(key)).fixedSize(horizontal: false, vertical: true)
                }
                .opacity(activeLine == nil || activeLine == index ? 1 : 0.45)
            }
            if !page.links.isEmpty {
                HStack(spacing: 10) {
                    ForEach(page.links, id: \.url) { link in
                        GuideLinkButton(link: link) { open(link.url) }
                    }
                }
            }
            if let tip = page.tipKey { GuideTip(text: L10n.t(tip), tone: .info) }
        }
    }

    private var files: some View {
        VStack(spacing: 10) {
            ForEach(scene.page.files, id: \.name) { GuideCodeBlock(code: $0.code, filename: $0.name) }
        }
    }

    // MARK: Moving on

    private var footer: some View {
        HStack(spacing: 12) {
            Button(L10n.t("proxyGuide.previous")) { move(-1) }
                .glassButtonStyle()
                .disabled(scene == ProxyGuideScene.allCases.first)
            Spacer()
            ForEach(ProxyGuideScene.allCases) { dot($0) }
            Spacer()
            if scene == ProxyGuideScene.allCases.last {
                Button(L10n.t("proxyGuide.finish")) { app.returnToPreviousView() }
                    .glassButtonStyle(prominent: true)
            } else {
                Button(L10n.t("common.next")) { move(1) }
                    .glassButtonStyle(prominent: true)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func dot(_ item: ProxyGuideScene) -> some View {
        Button {
            show(item)
        } label: {
            Capsule()
                .fill(item == scene ? Color.accentColor : Color.secondary.opacity(0.35))
                .frame(width: item == scene ? 20 : 7, height: 7)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.t(item.page.titleKey))
        .accessibilityLabel(L10n.t(item.page.titleKey))
        .accessibilityAddTraits(item == scene ? .isSelected : [])
    }

    private func start() {
        #if DEBUG
            if let captured = Self.captureScene {
                Self.captureScene = nil
                playback.rest(on: captured, at: captured.stillTime)
                return
            }
        #endif
        show(scene)
    }

    private func move(_ step: Int) {
        if let next = ProxyGuideScene(rawValue: scene.rawValue + step) { show(next) }
    }

    /// Plays the scene from its start; with Reduce Motion it shows the still picture.
    private func show(_ scene: ProxyGuideScene) {
        withAnimation(Motion.standard) {
            if Motion.isReduced {
                playback.rest(on: scene, at: scene.stillTime)
            } else {
                playback.go(to: scene, at: .now)
            }
        }
    }

    private func open(_ string: String) {
        guard Guide.isAllowed(string), let url = URL(string: string) else {
            feedback.toast(.error, L10n.t("proxyHelp.openLinkFailed"))
            return
        }
        openURL(url) { accepted in
            if !accepted { feedback.toast(.error, L10n.t("proxyHelp.openLinkFailed")) }
        }
    }
}

/// The drawing as wide as the page lets it be.
private struct ScaledStage: View {
    let frame: ProxyGuideFrame

    var body: some View {
        let size = ProxyGuideLayout.size
        Color.clear
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .frame(maxWidth: size.width * 1.15)
            .overlay {
                GeometryReader { geometry in
                    ProxyGuideStage(frame: frame)
                        .scaleEffect(geometry.size.width / size.width, anchor: .topLeading)
                }
            }
            .frame(maxWidth: .infinity)
    }
}
