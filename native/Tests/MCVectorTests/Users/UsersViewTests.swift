// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MCVectorCore
import Testing

@testable import MCVector

@Suite("UsersView")
@MainActor
struct UsersViewTests {
    private func entry(reason: String? = nil, level: UInt8? = nil, ip: String? = nil) -> PlayerEntry {
        PlayerEntry(
            uuid: nil, name: "Steve", level: level, created: nil, source: nil, expires: nil, reason: reason, ip: ip,
            bypassesPlayerLimit: nil)
    }

    // MARK: Lists

    @Test func theFourListsComeInReactsOrder() {
        #expect(UsersList.all.map(\.kind) == [.whitelist, .ops, .bannedPlayers, .bannedIps])
    }

    @Test func onlyBannedIPsAreIPs() {
        #expect(UsersList.all.filter(\.isIP).map(\.kind) == [.bannedIps])
    }

    @Test func everyListHasTranslatedTitlesAndARealSymbol() {
        for list in UsersList.all {
            #expect(StringCatalog.entries[list.titleKey]?.japanese != nil, "\(list.titleKey)")
            #expect(StringCatalog.entries[list.emptyKey]?.japanese != nil, "\(list.emptyKey)")
            #expect(NSImage(systemSymbolName: list.symbol, accessibilityDescription: nil) != nil)
        }
        #expect(Set(UsersList.all.map(\.id)).count == 4)
    }

    // MARK: Rows

    @Test func aRowWithNothingToAddHasNoMeta() {
        #expect(UserRow.meta(entry()) == nil)
        #expect(UserRow.meta(entry(reason: "")) == nil)
    }

    @Test func theReasonAndLevelAreJoined() {
        #expect(UserRow.meta(entry(reason: "Griefing")) == "Griefing")
        let level = L10n.t("users.level", ["level": "4"])
        #expect(UserRow.meta(entry(level: 4)) == level)
        #expect(UserRow.meta(entry(reason: "Admin", level: 4)) == "Admin · \(level)")
    }

    // MARK: Avatars

    @Test func theFirstAvatarIsThePlayersFace() {
        #expect(UserAvatar.url("Steve", stage: 0)?.absoluteString == "https://minotar.net/avatar/Steve/64")
    }

    @Test func afterAFailureItIsSteves() {
        #expect(UserAvatar.url("Unknown_Name", stage: 1)?.absoluteString == "https://minotar.net/avatar/MHF_Steve/64")
    }

    @Test func namesAreEncodedForTheURL() {
        #expect(UserAvatar.url("a b", stage: 0)?.absoluteString == "https://minotar.net/avatar/a%20b/64")
    }

    @Test func thePlaceholderLooksLikeAFullRow() {
        #expect(PlayerEntry.placeholder.reason == "Loading")
        #expect(PlayerEntry.placeholder.ip != nil)
    }
}
