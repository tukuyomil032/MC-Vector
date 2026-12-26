// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit

/// The names App Settings gives FilesKit's choices.
extension FilesViewMode {
    var titleKey: String { "native.files.view.\(rawValue)" }
}

extension FileIconStyle {
    var titleKey: String { "native.settings.fileIcons.\(rawValue)" }
}
