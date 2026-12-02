// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// How the plugin browser lays out its search controls (Settings › General ›
/// Display). `rows` is the default: tabs and count, then source, search,
/// category and sort. `field` folds the source and filters into one wide
/// search field (the UI Playground's "In the Field").
enum PluginsHeaderLayout: String, CaseIterable, Identifiable, Sendable {
    case rows
    case field

    static let storageKey = "plugins.headerLayout"
    static let fallback = PluginsHeaderLayout.rows

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .rows: "native.settings.pluginsHeader.rows"
        case .field: "native.settings.pluginsHeader.field"
        }
    }

    /// How many filters differ from their default, for the Filter button's count.
    nonisolated static func activeFilterCount(category: String?, sort: PluginSort) -> Int {
        (category == nil ? 0 : 1) + (sort == .relevance ? 0 : 1)
    }
}
