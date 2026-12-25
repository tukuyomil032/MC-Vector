// SPDX-License-Identifier: MIT

import Foundation

/// Where the Files view keeps its settings: a `UserDefaults` and the start of
/// every key it uses there. Two Files views with different prefixes keep
/// separate settings.
public struct FilesPreferences: @unchecked Sendable {
    // UserDefaults is thread-safe but not marked Sendable in every SDK.
    public let defaults: UserDefaults
    public let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "files.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    // MARK: Keys, for settings screens that bind to them with @AppStorage

    public var showsHiddenKey: String { prefix + "showHidden" }
    /// Icon view tile size in points.
    public var iconSizeKey: String { prefix + "iconSize" }
    /// The view of folders that have none of their own.
    public var defaultViewKey: String { prefix + "view.default" }
    public var groupingKey: String { prefix + "groupBy" }
    public var fileIconStyleKey: String { prefix + "icons.files" }
    public var folderIconStyleKey: String { prefix + "icons.folders" }
    package var toolbarLayoutKey: String { prefix + "toolbar.layout" }

    package func favoritesKey(rootID: String) -> String { prefix + "favorites:\(rootID)" }

    package func viewKey(rootID: String, folder: String) -> String { prefix + "view:\(rootID):\(folder)" }
}
