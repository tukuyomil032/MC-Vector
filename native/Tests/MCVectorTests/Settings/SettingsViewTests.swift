// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Testing

@testable import MCVector

@Suite("SettingsView")
struct SettingsViewTests {
    @Test func aBetaChannelNotesItsWarningAndStableDoesNot() {
        #expect(AppGeneralPane.channelNoteKey("beta") == "native.settings.betaWarning")
        #expect(AppGeneralPane.channelNoteKey("stable") == nil)
    }

    @Test func theAboutVersionAddsTheLastCheckOnceThereIsOne() {
        #expect(AboutPane.versionLine("MC-Vector Native 0.1.0 (1)", checked: nil) == "MC-Vector Native 0.1.0 (1)")
        #expect(AboutPane.versionLine("MC-Vector Native 0.1.0 (1)", checked: "") == "MC-Vector Native 0.1.0 (1)")
        #expect(
            AboutPane.versionLine("MC-Vector Native 0.1.0 (1)", checked: "Checked 2 hours ago")
                == "MC-Vector Native 0.1.0 (1) · Checked 2 hours ago")
    }

    @Test func theUnverifiedDownloadsWarningShowsOnlyWhileAllowed() {
        #expect(AppGeneralPane.securityNoteKey(allowUnverified: true) == "settings.security.warning")
        #expect(AppGeneralPane.securityNoteKey(allowUnverified: false) == nil)
    }

    @Test func theLanguageShownIsTheStoredOneOrTheCurrentOne() {
        #expect(AppGeneralPane.shownLanguage(stored: "ja", current: "en") == "ja")
        #expect(AppGeneralPane.shownLanguage(stored: nil, current: "en") == "en")
        #expect(AppGeneralPane.shownLanguage(stored: nil, current: "ja") == "ja")
    }

    @Test func theVersionShowsTheShortVersionAndTheBuild() {
        #expect(AboutPane.versionText(short: "0.9.1", build: "42") == "MC-Vector Native 0.9.1 (42)")
    }

    @Test func aMissingVersionPartShowsADash() {
        let dash = "\u{2013}"
        #expect(AboutPane.versionText(short: nil, build: "42") == "MC-Vector Native \(dash) (42)")
        #expect(AboutPane.versionText(short: "0.9.1", build: nil) == "MC-Vector Native 0.9.1 (\(dash))")
        #expect(AboutPane.versionText(short: nil, build: nil) == "MC-Vector Native \(dash) (\(dash))")
    }

    @Test(arguments: [
        "native.settings.section.appearance",
        "settings.language.label",
        "settings.language.options.en",
        "settings.language.options.ja",
        "native.settings.backupsLayout",
        "native.settings.pluginsPaging",
        "native.settings.fileIcons.files",
        "native.settings.fileIcons.folders",
        "native.settings.filesView",
        "native.files.showHidden",
        "settings.update.title",
        "settings.update.checkButton",
        "native.settings.updatesUnavailable",
        "native.settings.automaticUpdateChecks",
        "native.menu.checkForUpdates",
        "native.settings.pluginsHeader",
        "settings.update.idle",
        "settings.update.checkButton",
        "native.notPorted",
        "settings.update.channelLabel",
        "settings.update.channels.stable",
        "settings.update.channels.beta",
        "native.settings.betaWarning",
        "settings.security.title",
        "settings.security.label",
        "settings.security.warning",
        "native.settings.saveFailed",
        "common.close",
        "native.settings.tagline",
        "native.settings.author",
        "native.settings.license",
        "native.settings.support",
        "native.settings.reportIssue",
        "native.settings.thirdPartyNotices",
    ])
    func everyTextThePanesShowIsTranslated(key: String) {
        #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
    }

    @Test func everyChoiceTheGeneralPaneOffersIsTranslated() {
        let keys =
            BackupsLayout.allCases.map(\.titleKey) + PluginsPaging.allCases.map(\.titleKey)
            + FileIconStyle.allCases.map(\.titleKey) + FilesViewMode.allCases.map(\.titleKey)
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
