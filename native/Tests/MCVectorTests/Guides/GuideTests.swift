// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("Guide")
@MainActor
struct GuideTests {
    // MARK: Links

    @Test(arguments: [
        "https://papermc.io/downloads/velocity", "https://docs.papermc.io/velocity/",
        "https://dashboard.ngrok.com/get-started/your-authtoken", "https://DASHBOARD.ngrok.com/x",
    ])
    func allowedHostsOverHttpsOpen(url: String) {
        #expect(Guide.isAllowed(url))
    }

    @Test(arguments: [
        "http://papermc.io/", "https://example.com/", "https://evil.papermc.io.example.com/",
        "https://user:pass@papermc.io/", "https://papermc.io:8443/", "https://papermc.io/#top", "not a url",
        "file:///etc/passwd", "",
    ])
    func everythingElseIsRefused(url: String) {
        #expect(!Guide.isAllowed(url))
    }

    @Test(arguments: [Guide.proxy, Guide.ngrok])
    func everyLinkAGuideOffersIsAllowed(guide: Guide) {
        #expect(!guide.links.isEmpty)
        for link in guide.links {
            #expect(Guide.isAllowed(link.url), "\(link.url)")
        }
    }

    // MARK: Texts

    /// Every key a guide uses, so a missing translation fails here.
    private func keys(_ guide: Guide) -> [String] {
        var keys = guide.introKeys + [guide.checklistTitleKey, guide.linkFailedKey] + guide.checklistKeys
        keys += guide.summaries.flatMap { summary -> [String] in
            var keys = [summary.titleKey, summary.noteKey]
            if case .key(let key) = summary.value { keys.append(key) }
            return keys
        }
        for step in guide.steps {
            keys += [step.badgeKey, step.titleKey]
            for block in step.blocks {
                switch block {
                case .text(let key), .note(let key), .tip(let key, _): keys.append(key)
                case .item(let title, let notes): keys += [title] + notes
                case .code(_, let filename): if case .key(let key) = filename { keys.append(key) }
                case .links(let links): keys += links.map(\.titleKey)
                }
            }
        }
        if let doneKey = guide.doneKey { keys.append(doneKey) }
        return keys
    }

    @Test(arguments: [Guide.proxy, Guide.ngrok])
    func everyTextIsTranslated(guide: Guide) {
        for key in keys(guide) {
            #expect(StringCatalog.entries[key]?.english != nil, "\(key) has no English")
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key) has no Japanese")
        }
    }

    @Test(arguments: [Guide.proxy, Guide.ngrok])
    func aGuideHasThreeSummariesAndThreeSteps(guide: Guide) {
        #expect(guide.summaries.count == 3)
        #expect(guide.checklistKeys.count == 3)
        #expect(guide.steps.count == 3)
    }

    @Test func onlyTheProxyGuideEndsWithADoneTip() {
        #expect(Guide.proxy.doneKey == "proxyHelp.done")
        #expect(Guide.ngrok.doneKey == nil)
    }

    @Test func aLiteralIsShownAsWritten() {
        #expect(GuideText.literal("Velocity").text == "Velocity")
        #expect(GuideText.key("proxyHelp.minConfigValue").text == L10n.t("proxyHelp.minConfigValue"))
    }
}
