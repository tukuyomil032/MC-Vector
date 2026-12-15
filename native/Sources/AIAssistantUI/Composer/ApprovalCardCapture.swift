// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added for the host's capture tooling (debug builds only). Not the original Droppy Code.

#if DEBUG
    import AIAssistantCore
    import SwiftUI

    /// Capture tooling: the runtime's pending approvals as the real `ApprovalCard`s, without the
    /// rest of the chat. The host supplies `AssistantModel` through the environment.
    @available(macOS 26, *)
    public struct ApprovalCardCapture: View {
        let runtime: ChatRuntime

        public init(runtime: ChatRuntime) {
            self.runtime = runtime
        }

        public var body: some View {
            VStack(spacing: 12) {
                ForEach(runtime.approvals) { request in
                    ApprovalCard(request: request, runtime: runtime)
                }
            }
        }
    }
#endif
