// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import SwiftUI

    /// One sample per part, reading and writing the Playground's state.
    struct PlaygroundSample: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            switch state.part {
            case .appMotion: AppMotionSample(state: state)
            case .finderToolbar: FinderToolbarSample()
            case .filesWindow: FilesWindowSample()
            case .palette: PaletteSample(state: state)
            case .assistant: AssistantSample()
            case .icons: IconComparisonSample(state: state)
            case .iconsList: IconListSample(state: state)
            }
        }
    }
#endif
