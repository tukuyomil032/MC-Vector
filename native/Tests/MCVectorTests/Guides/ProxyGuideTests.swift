// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("ProxyGuide")
@MainActor
struct ProxyGuideTests {
    @Test func theScenesGoFromTheIdeaToJoining() {
        #expect(ProxyGuideScene.allCases == [.overview, .entrance, .connect, .protect, .join])
    }

    @Test(arguments: ProxyGuideScene.allCases)
    func everyTextIsTranslated(scene: ProxyGuideScene) {
        let page = scene.page
        let keys = [page.titleKey] + page.lineKeys + page.links.map(\.titleKey) + [page.tipKey].compactMap(\.self)
        for key in keys {
            #expect(StringCatalog.entries[key]?.english != nil, "\(key) has no English")
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key) has no Japanese")
        }
    }

    @Test(arguments: ["previous", "finish", "pause", "play"])
    func theButtonsAreTranslated(name: String) {
        #expect(StringCatalog.entries["proxyGuide.\(name)"]?.japanese != nil)
    }

    @Test(arguments: ProxyGuideScene.allCases)
    func theDrawingReachesEveryLine(scene: ProxyGuideScene) {
        #expect(scene.page.lineKeys.count == scene.lineStarts.count)
    }

    @Test func everyLinkIsAllowed() {
        let links = ProxyGuideScene.allCases.flatMap(\.page.links)
        #expect(!links.isEmpty)
        for link in links { #expect(Guide.isAllowed(link.url), "\(link.url)") }
    }

    /// The old guide sent people to a folder and a port that do not exist.
    @Test func theOldMistakesAreGone() {
        for page in ProxyGuideScene.allCases.map(\.page) {
            let texts = page.files.map(\.code) + page.files.map(\.name) + page.lineKeys.map { L10n.t($0) }
            for text in texts {
                #expect(!text.contains("servers/Proxy-Server"))
                #expect(!text.contains("25577"))
            }
        }
    }

    @Test func theAddressesMatchTheDrawing() throws {
        let code = try #require(ProxyGuideScene.connect.page.files.first?.code)
        for (name, port) in zip(ProxyGuideStage.serverNames, ProxyGuideStage.serverPorts) {
            #expect(code.contains("\(name) = \"127.0.0.1:\(port)\""))
        }
    }
}
