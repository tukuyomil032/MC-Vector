// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The Plugins view's switches in the window toolbar: Browse or Installed, and (while
/// browsing) the plugin site, each its own item. They are the system segmented control,
/// which macOS 26 draws in Liquid Glass only inside a toolbar. The server toolbar declares
/// them before the server controls so those stay at the right edge.
struct PluginsToolbarSwitches: CustomizableToolbarContent {
    let model: PluginsModel

    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "plugins.tab", placement: .primaryAction) {
            Picker(selection: Binding(get: { model.tab }, set: { model.tab = $0 })) {
                Text(L10n.t("plugins.browser.tabBrowse")).tag(PluginsTab.browse)
                Text(L10n.t("plugins.browser.tabInstalled", ["count": model.installed.count]))
                    .tag(PluginsTab.installed)
            } label: {
                Text(L10n.t("plugins.browser.viewSwitch"))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        // Added and removed as a whole: an item left empty has no size for the toolbar to
        // measure, and AppKit threw while laying the toolbar out.
        if Self.showsSource(tab: model.tab, sourceCount: model.support.sources.count) {
            ToolbarItem(id: "plugins.source", placement: .primaryAction) {
                Picker(selection: Binding(get: { model.source }, set: { model.changeSource($0) })) {
                    ForEach(model.support.sources, id: \.self) { source in
                        Text(L10n.t(source.titleKey)).tag(source)
                    }
                } label: {
                    Text(L10n.t("plugins.browser.platformLabel"))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    /// The site switch only filters Browse, and only when the server type has several sites.
    nonisolated static func showsSource(tab: PluginsTab, sourceCount: Int) -> Bool {
        tab == .browse && sourceCount > 1
    }
}
