// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import SwiftUI

/// A recording played once from a moment in it. It waits there, with its picture ready, until it plays.
struct TourClip: NSViewRepresentable {
    let url: URL
    let start: Double
    let isPlaying: Bool

    func makeNSView(context: Context) -> ClipView { ClipView(url: url, start: start) }

    func updateNSView(_ view: ClipView, context: Context) {
        if isPlaying { view.player.play() } else { view.player.pause() }
    }

    static func dismantleNSView(_ view: ClipView, coordinator: ()) { view.player.replaceCurrentItem(with: nil) }

    final class ClipView: NSView {
        let player: AVPlayer

        init(url: URL, start: Double) {
            player = AVPlayer(url: url)
            super.init(frame: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            wantsLayer = true
            player.isMuted = true
            player.actionAtItemEnd = .pause
            player.seek(
                to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            setAccessibilityElement(false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not from a nib") }
    }
}

/// A recording that runs round and round without a gap. With `isPlaying` off it rests on one picture.
struct TourVideo: NSViewRepresentable {
    let url: URL
    var isPlaying = true
    /// The picture to rest on, as a share of the length.
    static let restingShare = 0.42

    func makeNSView(context: Context) -> PlayerView { PlayerView() }

    func updateNSView(_ view: PlayerView, context: Context) { view.show(url, isPlaying: isPlaying) }

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var shown: (url: URL, isPlaying: Bool)?

        init() {
            super.init(frame: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            wantsLayer = true
            player.isMuted = true
            // The Mac may still go to sleep while a page waits.
            player.preventsDisplaySleepDuringVideoPlayback = false
            setAccessibilityElement(false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not from a nib") }

        func show(_ url: URL, isPlaying: Bool) {
            guard shown?.url != url || shown?.isPlaying != isPlaying else { return }
            shown = (url, isPlaying)
            looper?.disableLooping()
            player.removeAllItems()
            let item = AVPlayerItem(url: url)
            if isPlaying {
                looper = AVPlayerLooper(player: player, templateItem: item)
                player.play()
            } else {
                looper = nil
                player.pause()
                player.insert(item, after: nil)
                Task { [player] in
                    guard let length = try? await item.asset.load(.duration), player.currentItem === item else {
                        return
                    }
                    let time = CMTimeMultiplyByFloat64(length, multiplier: TourVideo.restingShare)
                    await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                }
            }
        }

        func stop() {
            looper?.disableLooping()
            player.pause()
            player.removeAllItems()
        }
    }
}
