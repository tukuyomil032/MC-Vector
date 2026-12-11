// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore

extension PluginVersionChoice {
    /// A version an install approval card offers; the tool already judged whether it fits.
    init(preview: PreviewPluginVersion) {
        self.init(
            id: preview.id, name: preview.name, gameVersions: preview.gameVersions, loaders: preview.loaders,
            published: preview.published.flatMap(PluginInspector.parseDate), isCompatible: preview.compatible)
    }
}
