// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("NgrokSettingsPage")
@MainActor
struct NgrokSettingsPageTests {
    @Test func thePageAndItsSectionsAreTranslated() {
        for key in [
            "native.settings.page.publicAccess", "native.settings.serverSection.ngrok",
            "native.settings.serverSection.ngrokStatus", "serverSettings.ngrok.title",
            "serverSettings.ngrok.description", "serverSettings.ngrok.onlineBadge",
            "serverSettings.ngrok.connectionGuide", "serverSettings.ngrok.changeToken",
            "serverSettings.ngrok.publicAddress", "serverSettings.ngrok.shareWithFriends",
            "serverSettings.ngrok.ready", "native.ngrok.log",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }

    @Test func theTokenSheetIsTranslated() {
        for key in [
            "serverSettings.ngrok.tokenRequired.title", "serverSettings.ngrok.tokenRequired.description",
            "serverSettings.ngrok.tokenRequired.label", "serverSettings.ngrok.tokenRequired.placeholder",
            "serverSettings.ngrok.tokenRequired.cancel", "serverSettings.ngrok.tokenRequired.saveAndConnect",
            "native.ngrok.showToken", "native.ngrok.hideToken",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }

    @Test func publicAccessIsItsOwnServerPage() {
        #expect(ServerPage.publicAccess.categories == [.publicAccess])
        #expect(
            GeneralSettingsCategory.publicAccess.sections.first?.rows.contains("serverSettings.ngrok.title") == true)
    }
}
