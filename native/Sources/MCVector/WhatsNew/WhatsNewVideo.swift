// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import SwiftUI

/// A recording that plays to its end, rests there for a moment and starts again.
struct WhatsNewVideo: NSViewRepresentable {
    let url: URL
    static let rest = Duration.seconds(3)

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }

    func updateNSView(_ view: PlayerView, context: Context) {}

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: NSView {
        private let player: AVPlayer
        private var repeating: Task<Void, Never>?

        init(url: URL) {
            let item = AVPlayerItem(url: url)
            player = AVPlayer(playerItem: item)
            super.init(frame: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            wantsLayer = true
            player.isMuted = true
            player.actionAtItemEnd = .pause
            // The Mac may still go to sleep while a page waits.
            player.preventsDisplaySleepDuringVideoPlayback = false
            setAccessibilityElement(false)
            repeating = Task { [player] in
                let ends = NotificationCenter.default.notifications(
                    named: AVPlayerItem.didPlayToEndTimeNotification, object: item
                )
                .map { _ in true }
                player.play()
                for await _ in ends {
                    // The end of a recording melts into its beginning, so it rests on the clean
                    // first picture rather than halfway.
                    await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                    try? await Task.sleep(for: WhatsNewVideo.rest)
                    guard !Task.isCancelled else { return }
                    player.play()
                }
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not from a nib") }

        func stop() {
            repeating?.cancel()
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }
}
