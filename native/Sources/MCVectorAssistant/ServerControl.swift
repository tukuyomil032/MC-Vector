// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The selected server's main-actor control surface used by assistant tools.
///
/// The app implements it over its `ServerRuntime`: starting, stopping and restarting go
/// through the same EULA and Java prompts as the toolbar buttons.
@MainActor
public protocol ServerControl: AnyObject, Sendable {
    var isRunning: Bool { get }
    /// Players currently online, nil when the app does not know (for example while stopped).
    var onlinePlayers: Int? { get }

    func start() async throws
    func stop() async throws
    func restart() async throws
    /// The newest console lines, oldest first, at most `limit` of them.
    func recentLogLines(limit: Int) -> [String]
}

/// Resolves an app localization key and substitutes named placeholders.
public typealias MCVectorAssistantLocalizer = @Sendable (_ key: String, _ arguments: [String: String]) -> String

public enum MCVectorAssistantLocalization {
    /// Looks the key up in the main bundle (en.lproj / ja.lproj), keeping the key when it is missing.
    public static let bundleLocalizer: MCVectorAssistantLocalizer = { key, arguments in
        let missing = "\u{0}missing"
        var value = Bundle.main.localizedString(forKey: key, value: missing, table: nil)
        if value == missing { value = key }
        return substitute(value, arguments)
    }

    /// Replaces `{name}` placeholders by name.
    public static func substitute(_ text: String, _ arguments: [String: String]) -> String {
        var value = text
        for (name, replacement) in arguments {
            value = value.replacingOccurrences(of: "{\(name)}", with: replacement)
        }
        return value
    }
}
