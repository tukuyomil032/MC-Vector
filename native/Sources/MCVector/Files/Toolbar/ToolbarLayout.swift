// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import GlassKit
import Observation

/// The Files toolbar's layout: buttons in order, with spaces between the
/// groups. Buttons next to each other share one piece of glass; a space
/// tears them apart. Saved in UserDefaults; the default set can come back.
@MainActor
@Observable
final class ToolbarLayout {
    /// Where the Files toolbar keeps its layout.
    static let filesKey = "files.toolbar.layout"
    /// The Files toolbar's layout, shared by the window toolbar and the
    /// editor in the Files view: Finder's, ‹ › left of the flexible space.
    static let files = ToolbarLayout(key: filesKey, defaults: finderDefaults, allItems: finderItems)

    // The token lists are constants, readable from any thread.

    /// Dragging this onto the bar restores the default set.
    nonisolated static let defaultSetToken = "toolbar.defaultSet"
    /// A new space, from the palette.
    nonisolated static let spaceToken = "space"

    nonisolated static let defaults: [String] = [
        "back", "forward", "space-1", "icons", "list", "columns", "gallery", "space-2", "group",
        "space-3", "new", "space-4", "rename", "duplicate", "move", "compress", "trash", "space-5", "finder",
        "space-6", "search",
    ]
    /// Every button the bar can hold. Compress turns into Extract while
    /// only zip files are selected, so Extract has no button of its own.
    nonisolated static let allItems = [
        "back", "forward", "icons", "list", "columns", "gallery", "group", "new", "rename", "duplicate",
        "move", "compress", "trash", "finder", "search", "selectAll", "favorites", "quicklook", "info",
        "copyPath", "hidden", "reload", "copy", "paste", "newFolderWithSelection", "share", "undo", "validate",
    ]

    /// The flexible space: what is before it sits on the left of the toolbar,
    /// what is after it on the right (Finder's ‹ › on the left, the rest on
    /// the right). There is at most one.
    nonisolated static let flexToken = "flex"

    /// Finder's layout (measured off macOS 26 Finder): ‹ › on the left, the
    /// rest on the right. Search is not in it: it stays at the right end.
    nonisolated static let finderDefaults: [String] = [
        "back", "forward", "flex", "icons", "list", "columns", "gallery", "space-1", "group", "space-2", "new",
        "space-3", "rename", "duplicate", "move", "compress", "trash", "space-4", "finder",
    ]
    nonisolated static let finderItems = [
        "back", "forward", "flex", "icons", "list", "columns", "gallery", "group", "new", "rename",
        "duplicate", "move", "compress", "trash", "finder", "selectAll", "favorites", "quicklook", "info",
        "copyPath", "hidden", "reload", "copy", "paste", "newFolderWithSelection", "share", "undo", "validate",
    ]

    private let key: String
    /// The set Restore Defaults brings back.
    let defaults: [String]
    /// Every button this bar can hold.
    let allItems: [String]
    private(set) var tokens: [String] {
        didSet { UserDefaults.standard.set(tokens, forKey: key) }
    }

    init(key: String, defaults: [String] = ToolbarLayout.defaults, allItems: [String] = ToolbarLayout.allItems) {
        self.key = key
        self.defaults = defaults
        self.allItems = allItems
        if let storedTokens = UserDefaults.standard.stringArray(forKey: key) {
            var validTokens = storedTokens.filter {
                allItems.contains($0) || Self.isSpace($0) || $0 == Self.flexToken
            }
            // A layout saved before the bar had a flexible space (one bar)
            // gets one after ‹ ›, once, so it splits as Finder's does. Taken
            // off later, it stays off.
            let flexKey = key + ".flexAdded"
            if allItems.contains(Self.flexToken), !UserDefaults.standard.bool(forKey: flexKey) {
                UserDefaults.standard.set(true, forKey: flexKey)
                if !validTokens.contains(Self.flexToken) {
                    let index = validTokens.firstIndex(of: "forward").map { $0 + 1 } ?? 0
                    validTokens.insert(Self.flexToken, at: index)
                }
            }
            let migratedTokens = Self.tidied(validTokens)
            tokens = migratedTokens
            if migratedTokens != storedTokens { UserDefaults.standard.set(migratedTokens, forKey: key) }
        } else {
            tokens = defaults
        }
    }

    static func isSpace(_ token: String) -> Bool { token.hasPrefix("space") }

    /// The tokens left and right of the flexible space.
    var sides: (left: [String], right: [String]) {
        let tokens = shownTokens
        guard let flex = tokens.firstIndex(of: Self.flexToken) else { return ([], tokens) }
        return (Array(tokens[..<flex]), Array(tokens[(flex + 1)...]))
    }

    /// Runs of buttons between spaces, in `tokens`.
    static func groups(of tokens: [String]) -> [[String]] {
        tokens.split(whereSeparator: isSpace).map(Array.init)
    }

    /// Groups as the bar draws them: runs of buttons between spaces.
    var groups: [[String]] {
        shownTokens.split(whereSeparator: Self.isSpace).map(Array.init)
    }

    /// While customizing, each space is shown as its own outlined gap.
    var editingGroups: [[String]] { Self.editingGroups(of: shownTokens) }

    /// `tokens` as the bar draws them while customizing.
    static func editingGroups(of tokens: [String]) -> [[String]] {
        var result: [[String]] = []
        var run: [String] = []
        for token in tokens {
            if Self.isSpace(token) {
                if !run.isEmpty { result.append(run) }
                result.append([token])
                run = []
            } else {
                run.append(token)
            }
        }
        if !run.isEmpty { result.append(run) }
        return result
    }

    var spaces: [String] { shownTokens.filter(Self.isSpace) }
    var available: [String] { allItems.filter { !tokens.contains($0) } }
    var isDefault: Bool { tokens == defaults }

    func reset() { tokens = defaults }

    /// The buttons in bar order, left side then right, for a landing that
    /// clears as a wave (spaces have nothing to clear).
    var landingWave: [String] {
        (sides.left + sides.right).filter { !Self.isSpace($0) && $0 != Self.flexToken }
    }

    /// What a liquid bar showing this layout does while customized: draws a
    /// hovering drop, makes it, and clears the default set as a wave.
    var glassEditing: GlassBarEditing {
        let layout = self
        return GlassBarEditing(
            hover: { layout.hover = $0 },
            drop: { landing in
                layout.drop(landing)
                if landing.dragged == Self.defaultSetToken {
                    GlassBarDrag.shared.landed(layout.landingWave)
                }
            })
    }

    func remove(_ token: String) {
        tokens.removeAll { $0 == token }
        tidy()
    }

    /// A drag over the bar while customizing; the bar is drawn as if it were
    /// dropped there (`shownTokens`). Not saved.
    var hover: GlassBarHover?

    /// A space the hovered drop would add; drawn, but not a drop target.
    static let newSpacePrefix = "space-new"

    /// What the bar draws: the layout as the hovered drop would leave it.
    /// A button being dragged stays where it was (faded) until the pointer
    /// is over another one: closing its gap at once slid its neighbor under
    /// the pointer, and a 6 pt slip joined it to that group (real-mouse trace).
    var shownTokens: [String] {
        if let hover, let placed = placing(hover, newSpace: { Self.newSpacePrefix + "-\($0)" }) {
            return placed
        }
        return tokens
    }

    /// Drops the dragged button where `landing` says. Beside or onto a
    /// button it joins that button's group; in the middle of a space it
    /// becomes a group of its own.
    func drop(_ landing: GlassBarHover) {
        hover = nil
        if landing.dragged == Self.defaultSetToken { return reset() }
        if let placed = placing(landing, newSpace: { _ in newSpace() }) { tokens = placed }
    }

    /// `tokens` with the drop made; nil when it cannot land there.
    private func placing(_ landing: GlassBarHover, newSpace: (Int) -> String) -> [String]? {
        let dragged = landing.dragged
        guard dragged != Self.defaultSetToken else { return defaults }
        // Search and other fixed pieces are not part of the layout.
        guard dragged == Self.spaceToken || Self.isSpace(dragged) || allItems.contains(dragged) else { return nil }
        var spaces = 0
        func space() -> String {
            spaces += 1
            return newSpace(spaces)
        }
        let token = dragged == Self.spaceToken ? space() : dragged
        var list = tokens.filter { $0 != token }
        guard let index = list.firstIndex(of: landing.target) else { return nil }
        let isSpaceTarget = Self.isSpace(landing.target) || landing.target == Self.flexToken
        let isButton = !Self.isSpace(token) && token != Self.flexToken
        // Beside a button it always joins that button's group (a separate
        // group from the outer part of a group's end button made the bar
        // jump under the pointer: real-mouse trace, C5-5). Only the middle
        // of a space makes a group of its own.
        switch landing.placement {
        case .before:
            list.insert(token, at: index)
        case .after:
            list.insert(token, at: index + 1)
        case .onto:
            list.insert(token, at: isSpaceTarget ? index : index + 1)
        case .alone:
            list.insert(contentsOf: isButton && isSpaceTarget ? [token, space()] : [token], at: index + 1)
        }
        return Self.tidied(list)
    }

    /// No space at either end, never two in a row.
    private func tidy() {
        let result = Self.tidied(tokens)
        if result != tokens { tokens = result }
    }

    /// Removes redundant spaces around button groups and the flexible space.
    static func tidied(_ tokens: [String]) -> [String] {
        var result: [String] = []
        for token in tokens {
            let last = result.last ?? ""
            if Self.isSpace(token), result.isEmpty || Self.isSpace(last) || last == Self.flexToken { continue }
            // The flexible space already separates; a space beside it would not.
            if token == Self.flexToken, Self.isSpace(last) { result.removeLast() }
            result.append(token)
        }
        while let last = result.last, Self.isSpace(last) { result.removeLast() }
        return result
    }

    private func newSpace() -> String {
        var number = 1
        while tokens.contains("space-\(number)") { number += 1 }
        return "space-\(number)-\(UUID().uuidString.prefix(4))"
    }
}
