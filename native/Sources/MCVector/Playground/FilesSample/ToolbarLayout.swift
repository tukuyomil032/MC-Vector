// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation
    import Observation

    /// A customizable bar's layout: buttons in order, with spaces between the
    /// groups. Buttons next to each other share one piece of glass; a space
    /// tears them apart. Saved in UserDefaults; the default set can come back.
    @MainActor
    @Observable
    final class ToolbarLayout {
        /// Dragging this onto the bar restores the default set.
        static let defaultSetToken = "toolbar.defaultSet"
        /// A new space, from the palette.
        static let spaceToken = "space"

        static let defaults: [String] = [
            "back", "forward", "up", "space-1", "icons", "list", "columns", "gallery", "space-2", "group",
            "space-3", "new", "space-4", "rename", "duplicate", "move", "compress", "trash", "space-5", "finder",
            "space-6", "search",
        ]
        /// Every button the bar can hold.
        static let allItems = [
            "back", "forward", "up", "icons", "list", "columns", "gallery", "group", "new", "rename", "duplicate",
            "move", "compress", "trash", "finder", "search", "quicklook", "info", "copyPath", "hidden",
        ]

        private let key: String
        private(set) var tokens: [String] {
            didSet { UserDefaults.standard.set(tokens, forKey: key) }
        }

        init(key: String) {
            self.key = key
            tokens = UserDefaults.standard.stringArray(forKey: key) ?? Self.defaults
        }

        static func isSpace(_ token: String) -> Bool { token.hasPrefix("space") }

        /// Groups as the bar draws them: runs of buttons between spaces.
        var groups: [[String]] {
            tokens.split(whereSeparator: Self.isSpace).map(Array.init)
        }

        /// While customizing, each space is shown as its own empty piece.
        var editingGroups: [[String]] {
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

        var spaces: [String] { tokens.filter(Self.isSpace) }
        var available: [String] { Self.allItems.filter { !tokens.contains($0) } }
        var isDefault: Bool { tokens == Self.defaults }

        func reset() { tokens = Self.defaults }

        func remove(_ token: String) {
            tokens.removeAll { $0 == token }
            tidy()
        }

        /// Drops `dragged` on `target`. Before the first button of a group or
        /// after the last one, it becomes its own group; inside a group, or onto
        /// a button, it joins that group (merge by stacking).
        func drop(_ dragged: String, on target: String, _ placement: Placement) {
            if dragged == Self.defaultSetToken { return reset() }
            let token = dragged == Self.spaceToken ? newSpace() : dragged
            var list = tokens.filter { $0 != token }
            guard let index = list.firstIndex(of: target) else { return }
            let isSpaceTarget = Self.isSpace(target)
            let startsGroup = index == 0 || Self.isSpace(list[index - 1])
            let endsGroup = index == list.count - 1 || Self.isSpace(list[index + 1])
            switch placement {
            case .before:
                let separate = !Self.isSpace(token) && !isSpaceTarget && startsGroup && index > 0
                list.insert(contentsOf: separate ? [token, newSpace()] : [token], at: index)
            case .after:
                let separate = !Self.isSpace(token) && !isSpaceTarget && endsGroup
                list.insert(contentsOf: separate ? [newSpace(), token] : [token], at: index + 1)
            case .onto:
                list.insert(token, at: isSpaceTarget ? index : index + 1)
            }
            tokens = list
            tidy()
        }

        /// Gathers the selected buttons into one group where the first of them was.
        func group(_ ids: Set<String>) {
            let ordered = tokens.filter { ids.contains($0) }
            guard ordered.count > 1, let first = tokens.firstIndex(of: ordered[0]) else { return }
            var list = tokens
            list.removeAll { ids.contains($0) }
            let at = min(first, list.count)
            var block = ordered
            if at > 0, !Self.isSpace(list[at - 1]) { block.insert(newSpace(), at: 0) }
            if at < list.count, !Self.isSpace(list[at]) { block.append(newSpace()) }
            list.insert(contentsOf: block, at: at)
            tokens = list
            tidy()
        }

        enum Placement { case before, onto, after }

        /// No space at either end, never two in a row.
        private func tidy() {
            var result: [String] = []
            for token in tokens {
                if Self.isSpace(token), result.isEmpty || Self.isSpace(result.last ?? "") { continue }
                result.append(token)
            }
            while let last = result.last, Self.isSpace(last) { result.removeLast() }
            if result != tokens { tokens = result }
        }

        private func newSpace() -> String {
            var number = 1
            while tokens.contains("space-\(number)") { number += 1 }
            return "space-\(number)-\(UUID().uuidString.prefix(4))"
        }
    }
#endif
