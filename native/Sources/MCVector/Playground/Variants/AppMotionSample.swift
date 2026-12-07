// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The app-wide pieces of phase D: a backup sharpening as it is made
    /// (glassProgressFocus, 3 pt) and the Settings server card opening its
    /// server list in a popover, as the Plugins filter does.
    struct AppMotionSample: View {
        @Bindable var state: PlaygroundState
        @State private var progress = 0.0
        @State private var server = "survival"
        @State private var showsServers = false

        private static let servers = [("survival", "Survival"), ("creative", "Creative"), ("lobby", "Lobby")]

        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                card
                backup
            }
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                progress = 0
                for _ in 0..<(state.autoplayRepeats * 5) where !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(0.9))
                    progress = progress >= 1 ? 0 : min(progress + 0.25, 1)
                }
            }
        }

        // MARK: Server card

        private var card: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(playgroundText("サーバーのカード", "Server card")).font(.headline)
                Button {
                    showsServers.toggle()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "server.rack")
                            .frame(width: 40, height: 40)
                            .background(.green.gradient, in: RoundedRectangle(cornerRadius: 9))
                            .foregroundStyle(.white)
                        Text(Self.servers.first { $0.0 == server }?.1 ?? "")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showsServers, arrowEdge: .bottom) {
                    Form {
                        Picker(playgroundText("サーバー", "Server"), selection: $server) {
                            ForEach(Self.servers, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    .formStyle(.grouped)
                    .frame(width: 300)
                    .onChange(of: server) { showsServers = false }
                }
                .frame(width: 240)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    // Where the card capture clicks.
                    PlaygroundWindow.segmentedFrames["serverCard"] = $0
                }
            }
        }

        // MARK: Backup

        private var backup: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(playgroundText("作成中のぼかし（3pt）", "Backup blur (3 pt)")).font(.headline)
                HStack(spacing: 10) {
                    Slider(value: $progress, in: 0...1).frame(width: 200)
                    Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    Button(playgroundText("自動で動かす", "Autoplay"), systemImage: "play.fill") {
                        state.autoplayRun += 1
                    }
                    .glassButtonStyle()
                }
                VStack(alignment: .leading, spacing: 4) {
                    RollingPercent(label: playgroundText("バックアップを作成中…", "Creating backup…"), fraction: progress)
                    Text("world/region/r.0.0.mca").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .glassProgressFocus(progress)
                .frame(width: 420, alignment: .leading)
                .animation(Motion.value, value: progress)
            }
        }
    }
#endif
