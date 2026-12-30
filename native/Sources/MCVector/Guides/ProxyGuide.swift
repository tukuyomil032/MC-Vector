// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The words, files and links of each scene of the proxy guide. No drawing.
struct ProxyGuidePage: Equatable, Sendable {
    struct File: Equatable, Sendable {
        let name: String
        let code: String
    }

    let titleKey: String
    /// As many as the scene's `lineStarts`.
    let lineKeys: [String]
    /// Steps to do in order; otherwise plain facts.
    var isNumbered = true
    var files: [File] = []
    var links: [Guide.Link] = []
    var tipKey: String?
}

extension ProxyGuideScene {
    var page: ProxyGuidePage {
        switch self {
        case .overview:
            ProxyGuidePage(titleKey: "proxyGuide.overview.title", lineKeys: lineKeys("overview"), isNumbered: false)
        case .entrance:
            ProxyGuidePage(
                titleKey: "proxyGuide.entrance.title", lineKeys: lineKeys("entrance"),
                links: [
                    Guide.Link(titleKey: "proxyHelp.openPaperVelocity", url: "https://papermc.io/downloads/velocity"),
                    Guide.Link(titleKey: "proxyHelp.openVelocityDocs", url: "https://docs.papermc.io/velocity/"),
                ],
                tipKey: "proxyGuide.entrance.tip")
        case .connect:
            ProxyGuidePage(
                titleKey: "proxyGuide.connect.title", lineKeys: lineKeys("connect"),
                files: [ProxyGuidePage.File(name: "velocity.toml", code: Self.serversCode)],
                tipKey: "proxyGuide.connect.tip")
        case .protect:
            ProxyGuidePage(
                titleKey: "proxyGuide.protect.title", lineKeys: lineKeys("protect"),
                files: [
                    ProxyGuidePage.File(name: "velocity.toml", code: "player-info-forwarding-mode = \"modern\""),
                    ProxyGuidePage.File(name: "config/paper-global.yml", code: Self.secretCode),
                    ProxyGuidePage.File(name: "server.properties", code: "server-ip=127.0.0.1"),
                ],
                tipKey: "proxyGuide.protect.tip")
        case .join:
            ProxyGuidePage(
                titleKey: "proxyGuide.join.title", lineKeys: lineKeys("join"), tipKey: "proxyGuide.join.tip")
        }
    }

    private func lineKeys(_ name: String) -> [String] { (1...3).map { "proxyGuide.\(name).line\($0)" } }

    private static let serversCode = """
        bind = "0.0.0.0:25565"

        [servers]
        lobby = "127.0.0.1:25566"
        survival = "127.0.0.1:25567"
        try = ["lobby"]
        """

    private static let secretCode = """
        proxies:
          velocity:
            enabled: true
            online-mode: true
            secret: "<forwarding.secret>"
        """
}
