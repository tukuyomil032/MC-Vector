// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The console's command line with "jump to latest" tearing off its glass
    /// (GlassTearOff), over a log, to compare Apple's melting with GlassKit's.
    struct TearOffSample: View {
        @Bindable var state: PlaygroundState
        @State private var isTorn = false
        @State private var command = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                VariantPicker(label: playgroundText("くっつき", "Melting"), selection: $state.melt) { $0.summary }
                HStack(spacing: 10) {
                    Button(
                        isTorn ? playgroundText("戻す", "Melt back") : playgroundText("ちぎる", "Tear off"),
                        systemImage: isTorn ? "arrow.down.to.line" : "arrow.up"
                    ) { isTorn.toggle() }
                    .glassButtonStyle()
                    Button(playgroundText("自動で動かす", "Autoplay"), systemImage: "play.fill") {
                        state.autoplayRun += 1
                    }
                    .glassButtonStyle()
                }
                VStack(spacing: 0) {
                    log
                    Divider()
                    GlassTearOff(isTorn: isTorn, isSwollen: isFocused) {
                        HStack(spacing: 8) {
                            Text(">").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                            TextField(playgroundText("コマンド", "Command"), text: $command)
                                .textFieldStyle(.plain)
                                .font(.system(.body, design: .monospaced))
                                .focused($isFocused)
                            Button(playgroundText("送信", "Send")) { command = "" }
                                .glassButtonStyle(prominent: true)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 4)
                        .padding(.vertical, 4)
                    } piece: {
                        Button {
                            isTorn = false
                        } label: {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(playgroundText("最新へ", "Jump to latest"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .frame(maxWidth: 560)
                .background(.background, in: RoundedRectangle(cornerRadius: 10))
            }
            .environment(\.glassMeltStyle, state.melt.style)
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                for _ in 0..<(state.autoplayRepeats * 2) where !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.4))
                    isTorn.toggle()
                }
            }
        }

        /// A few log lines behind the floating piece.
        private var log: some View {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(0..<9, id: \.self) { line in
                    Text("[12:0\(line):14 INFO]: Player\(line) joined the game")
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }
#endif
