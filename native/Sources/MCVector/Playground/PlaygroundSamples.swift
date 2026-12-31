// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import SwiftUI

    /// One sample per part, reading and writing the Playground's state.
    struct PlaygroundSample: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            switch state.part {
            case .edgeGlow: EdgeGlowSample(state: state)
            case .tourHaptics: TourHapticsSample(state: state)
            case .pluginsTabs: PluginsTabsSample(state: state)
            case .whatsNew: WhatsNewSample(state: state)
            case .welcomeTour: WelcomeTourSample()
            case .cardTilt: CardTiltSample(state: state)
            case .sidebarBlur: SidebarBlurSample(state: state)
            case .appMotion: AppMotionSample(state: state)
            case .filesWindow: FilesWindowSample()
            case .palette: PaletteSample(state: state)
            case .assistant: AssistantSample()
            }
        }
    }
#endif
