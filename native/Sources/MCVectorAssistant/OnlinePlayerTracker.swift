// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Tracks who is online from the server's own log lines, never from chat.
///
/// Vanilla, Paper, Spigot and Forge log `<name> joined the game` and `<name> left the game` at
/// INFO level. A chat line is `<name> text` inside angle brackets, so it never matches. The count
/// is the size of a set of names: a repeated join line or a leave for an unknown name changes
/// nothing. Reset it when the server stops.
public struct OnlinePlayerTracker: Sendable {
    public private(set) var players: Set<String> = []
    public var count: Int { players.count }

    public init() {}

    public mutating func reset() { players.removeAll() }

    public mutating func consume(_ line: String) {
        // "[12:30:00] [Server thread/INFO]: ", "[12:30:00 INFO]: " or Forge's
        // "[12:30:00] [Server thread/INFO] [minecraft/MinecraftServer]: ": bracketed groups, then a colon.
        guard let prefix = line.range(of: #"^\s*(?:\[[^\]\n]*\]\s*)+:?\s*"#, options: .regularExpression),
            line[prefix].contains("INFO]")
        else { return }
        let message = line[prefix.upperBound...].trimmingCharacters(in: .whitespaces)
        guard message.range(of: #"^[A-Za-z0-9_]{1,16} (?:joined|left) the game$"#, options: .regularExpression) != nil
        else { return }
        let parts = message.split(separator: " ")
        let name = String(parts[0])
        if parts[1] == "joined" { players.insert(name) } else { players.remove(name) }
    }

    public mutating func consume<S: Sequence>(lines: S) where S.Element == String {
        for line in lines { consume(line) }
    }
}
