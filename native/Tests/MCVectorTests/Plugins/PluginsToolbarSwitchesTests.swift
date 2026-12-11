// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct PluginsToolbarSwitchesTests {
    @Test func theSiteSwitchShowsOnlyWhileBrowsingSeveralSites() {
        #expect(PluginsToolbarSwitches.showsSource(tab: .browse, sourceCount: 3))
        #expect(!PluginsToolbarSwitches.showsSource(tab: .browse, sourceCount: 1))
        #expect(!PluginsToolbarSwitches.showsSource(tab: .installed, sourceCount: 3))
    }
}
