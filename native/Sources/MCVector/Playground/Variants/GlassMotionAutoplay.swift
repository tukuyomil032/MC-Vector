// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// Plays the scenes of the iOS recording on the Glass Motion sample, so they
    /// can be recorded and compared: hold, drag, let go, switch screens, tear
    /// a group apart and melt it back. Waits follow the Playground's slowdown.
    @MainActor
    struct GlassMotionAutoplay {
        let state: PlaygroundState

        func run() async {
            state.isSearchScreen = false
            state.isEditorScreen = false
            state.splitsTrash = false
            await wait(state.autoplayDelay)

            // iOS: hold the search capsule and pull it left, then open search.
            await hold(\.iosPress, "search", to: CGSize(width: -70, height: 0))
            await wait(0.5)
            state.isSearchScreen = true
            await wait(1.0)
            // Pull the search field toward the back button: they grow a neck.
            await hold(\.iosPress, "field", to: CGSize(width: -120, height: 0))
            await wait(0.5)
            await hold(\.iosPress, "back", to: .zero)
            state.isSearchScreen = false
            await wait(1.0)
            // Hold "0 +" and drag down: it swells into "0pt" and follows.
            await hold(\.iosPress, "plus", to: CGSize(width: 10, height: 30))
            await wait(0.8)

            // Files: tear Trash off its group and melt it back.
            state.splitsTrash = true
            await wait(1.0)
            state.splitsTrash = false
            await wait(1.0)
            await hold(\.filesPress, "trash", to: CGSize(width: 50, height: 0))
            await wait(0.6)
            state.isEditorScreen = true
            await wait(1.2)
            state.isEditorScreen = false
            await wait(1.0)
        }

        /// Presses a button, drags it to `drag` over half a second, holds, lets go.
        private func hold(
            _ press: ReferenceWritableKeyPath<PlaygroundState, GlassScriptedPress?>, _ id: String, to drag: CGSize
        ) async {
            state[keyPath: press] = GlassScriptedPress(id: id)
            await wait(0.35)
            let steps = 30
            for step in 1...steps {
                let share = CGFloat(step) / CGFloat(steps)
                state[keyPath: press] = GlassScriptedPress(
                    id: id, drag: CGSize(width: drag.width * share, height: drag.height * share))
                await wait(0.5 / Double(steps))
            }
            await wait(0.4)
            state[keyPath: press] = nil
        }

        private func wait(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds * state.slowdown))
        }
    }
#endif
