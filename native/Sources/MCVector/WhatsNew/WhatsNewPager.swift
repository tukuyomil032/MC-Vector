// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One new feature: a recording of it over a headline and a line of explanation.
struct WhatsNewItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let text: String
    let video: URL
}

/// Which feature is shown.
struct WhatsNewPager: Equatable, Sendable {
    let count: Int
    private(set) var index = 0

    init(count: Int) { self.count = count }

    var isFirst: Bool { index == 0 }
    var isLast: Bool { index >= count - 1 }

    /// Goes to the next feature. False on the last one: there is nothing more to show.
    mutating func advance() -> Bool {
        guard !isLast else { return false }
        index += 1
        return true
    }

    mutating func goBack() { index = max(0, index - 1) }
}
