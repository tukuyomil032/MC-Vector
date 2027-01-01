// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

#if canImport(FoundationModels)
    import FoundationModels
#endif

/// Tells a question from a request. Asked whether the server runs, the small model read
/// "The server is stopped." and called `stop_server` next, whatever its instructions, the tools'
/// descriptions or the tool's result said about it.
enum OnDeviceQuestion {
    /// Whether the message only asks for information. False when that cannot be told: the
    /// approval card still stands between the model and the server.
    static func onlyAsks(_ message: String) async -> Bool {
        #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                let session = LanguageModelSession(
                    instructions: """
                        You sort messages sent to the manager of a Minecraft server.
                        "action": the user wants the server started, stopped, restarted or backed up, or \
                        something else done. A polite question such as "Can you start it?" is an action. \
                        So is agreeing ("yes, please").
                        "information": the user only wants to know something, such as whether the server is running.
                        """)
                let verdict = try? await session.respond(
                    to: "Message:\n\(message.prefix(1_000))", generating: Verdict.self,
                    options: GenerationOptions(sampling: .greedy)
                ).content
                return verdict?.wants == .information
            }
        #endif
        return false
    }

    #if canImport(FoundationModels)
        @available(macOS 26, *)
        @Generable
        enum Wish {
            case information, action
        }

        @available(macOS 26, *)
        @Generable
        struct Verdict {
            @Guide(
                description: """
                    information: the user only wants to know something. action: the user wants something done, \
                    also when asked politely as a question, or agrees to a proposal.
                    """)
            var wants: Wish
        }
    #endif
}
