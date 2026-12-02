// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// The Console's rules, apart from its view: the level filter, the search
/// (plain or regex), stepping through matches, pins, and the status line.
enum ConsoleFilter {
    /// React keeps at most five pinned lines.
    static let maxPins = 5

    /// The lines shown under a level filter (all of them without one).
    static func visible(_ entries: [ServerRuntime.Entry], level: LogLevel?) -> [ServerRuntime.Entry] {
        guard let level else { return entries }
        return entries.filter { $0.level == level }
    }

    /// The search as a test on a line: nil for an empty query, a failure for
    /// a regex that does not compile. Both kinds ignore case.
    static func matcher(query: String, regex: Bool) -> Result<(String) -> Bool, Error>? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if regex {
            do {
                let compiled = try Regex(trimmed).ignoresCase()
                return .success { $0.contains(compiled) }
            } catch {
                return .failure(error)
            }
        }
        return .success { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    /// Ids of the lines the search matches, in order.
    static func matchIDs(_ entries: [ServerRuntime.Entry], matcher: Result<(String) -> Bool, Error>?) -> [Int] {
        guard case .success(let matches)? = matcher else { return [] }
        return entries.filter { matches($0.text) }.map(\.id)
    }

    /// The match `delta` away from `current`, wrapping; `current` when there are none.
    static func step(_ current: Int, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return current }
        return ((current + delta) % count + count) % count
    }

    /// Pinned lines still in the log, in pin order.
    static func pinned(_ entries: [ServerRuntime.Entry], ids: [Int]) -> [ServerRuntime.Entry] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    /// Pins or unpins `id`; at the limit a new pin is refused (`refused` true).
    static func togglePin(_ id: Int, in ids: [Int]) -> (ids: [Int], refused: Bool) {
        var ids = ids
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else if ids.count >= maxPins {
            return (ids, true)
        } else {
            ids.append(id)
        }
        return (ids, false)
    }

    /// Where players connect: the server's port, else Minecraft's default.
    static func address(port: Int64?) -> String {
        "localhost:\(port ?? 25_565)"
    }

    /// How long each address stays before the other replaces it.
    static let addressSwap: Duration = .seconds(3)

    /// The address the console shows: with a public ngrok address, the local
    /// and public ones take turns (React ConsoleView); otherwise the local one.
    static func shownAddress(port: Int64?, publicAddress: String?, showsPublic: Bool) -> String {
        if showsPublic, let publicAddress, !publicAddress.isEmpty { return publicAddress }
        return address(port: port)
    }

    /// "used / total MB" while memory is known; nil before the first sample.
    static func memoryText(usedBytes: UInt64?, totalMb: UInt64?) -> String? {
        guard let usedBytes else { return nil }
        return L10n.t(
            "console.memory.value",
            [
                "used": usedBytes / 1_048_576, "total": totalMb.map(String.init) ?? "–",
                "unit": L10n.t("console.memory.unit"),
            ])
    }

    /// The text a log save writes: one line each, ending with a newline.
    static func savedText(_ entries: [ServerRuntime.Entry]) -> String {
        entries.map(\.text).joined(separator: "\n").appending("\n")
    }
}

/// The command line's history: ↑ goes back, ↓ forward, and the unsent draft
/// comes back past the newest. Saved per server, at most `max` commands.
struct CommandHistory: Equatable {
    static let max = 100

    private(set) var items: [String]
    private(set) var index: Int?
    private(set) var draft = ""

    init(items: [String] = []) {
        self.items = items
    }

    /// The text to show after ↑ (`delta` -1) or ↓ (+1) with `text` in the
    /// field; nil when nothing changes.
    mutating func recall(_ delta: Int, text: String) -> String? {
        guard !items.isEmpty else { return nil }
        if index == nil {
            guard delta < 0 else { return nil }
            draft = text
            index = items.count
        }
        let next = (index ?? items.count) + delta
        if next >= items.count {
            index = nil
            return draft
        }
        index = Swift.max(0, next)
        return items[index ?? 0]
    }

    /// Adds a sent command (not twice in a row), keeps the newest `max`, and
    /// leaves history browsing.
    mutating func record(_ command: String) {
        if items.last != command { items.append(command) }
        if items.count > Self.max { items.removeFirst(items.count - Self.max) }
        index = nil
        draft = ""
    }
}
