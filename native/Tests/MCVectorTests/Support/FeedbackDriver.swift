// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

@testable import MCVector

/// Answers FeedbackCenter's confirmations and prompts the way a user would,
/// so actions that ask can run to the end in a test.
@MainActor
enum FeedbackDriver {
    /// Waits for a confirmation, answers it, and returns its title (nil if none came).
    @discardableResult
    static func confirm(_ feedback: FeedbackCenter, accept: Bool = true) async -> String? {
        for _ in 0..<200 {
            if case .confirm(let request) = feedback.modal {
                feedback.finishConfirm(accept)
                return request.title
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    /// Waits for a prompt and submits `value` (its default when nil), or
    /// cancels when `cancel`. Returns the request it answered.
    @discardableResult
    static func prompt(
        _ feedback: FeedbackCenter, with value: String? = nil, cancel: Bool = false
    ) async -> FeedbackCenter.PromptRequest? {
        for _ in 0..<200 {
            if case .prompt(let request) = feedback.modal {
                feedback.finishPrompt(cancel ? nil : value ?? request.defaultValue)
                return request
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    /// Waits for an error alert, dismisses it, and returns it.
    @discardableResult
    static func error(_ feedback: FeedbackCenter) async -> FeedbackCenter.ErrorRequest? {
        for _ in 0..<200 {
            if case .error(let request) = feedback.modal {
                feedback.finishError()
                return request
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}
