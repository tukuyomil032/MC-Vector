// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A setup guide's content (React NgrokGuideView), apart
/// from GuideView, which draws it. Texts are localization keys.
struct Guide: Equatable, Sendable {
    /// One of the three cards at the top.
    struct Summary: Equatable, Sendable {
        let titleKey: String
        /// A literal value ("tcp://host:port") or a key ("ngrokGuide.summary.obtainValue").
        let value: GuideText
        let noteKey: String
    }

    enum Tone: Equatable, Sendable { case info, warning }

    /// A link out to the browser; only `allowedHosts` may open.
    struct Link: Equatable, Sendable {
        let titleKey: String
        let url: String
        var isProminent = false
    }

    enum Block: Equatable, Sendable {
        case text(String)
        case note(String)
        case code(String, filename: GuideText)
        case links([Link])
        case tip(String, Tone)
    }

    struct Step: Equatable, Sendable {
        let badgeKey: String
        let titleKey: String
        let blocks: [Block]
    }

    let introKeys: [String]
    let summaries: [Summary]
    let checklistTitleKey: String
    let checklistKeys: [String]
    let steps: [Step]
    /// The toast when a link cannot open.
    let linkFailedKey: String

    /// Hosts the guides may open (React guide-links.ts).
    static let allowedHosts: Set<String> = ["papermc.io", "docs.papermc.io", "dashboard.ngrok.com"]

    /// https, an allowed host, and no user, password, port or fragment.
    static func isAllowed(_ string: String) -> Bool {
        guard let url = URL(string: string), url.scheme == "https", let host = url.host()?.lowercased()
        else { return false }
        return url.user() == nil && url.password() == nil && url.port == nil && url.fragment() == nil
            && allowedHosts.contains(host)
    }

    /// Every link the guide offers, for tests and checks.
    var links: [Link] {
        steps.flatMap(\.blocks).flatMap { block -> [Link] in
            if case .links(let links) = block { return links }
            return []
        }
    }
}

/// Text that is either shown as written or looked up.
enum GuideText: Equatable, Sendable {
    case literal(String)
    case key(String)

    var text: String {
        switch self {
        case .literal(let text): text
        case .key(let key): L10n.t(key)
        }
    }
}

extension Guide {
    /// The ngrok setup guide (NGROK-*).
    static let ngrok = Guide(
        introKeys: ["ngrokGuide.introText", "ngrokGuide.introRequirements"],
        summaries: [
            Summary(
                titleKey: "ngrokGuide.summary.requirementsLabel", value: .key("ngrokGuide.summary.requirementsValue"),
                noteKey: "ngrokGuide.summary.requirementsNote"),
            Summary(
                titleKey: "ngrokGuide.summary.obtainLabel", value: .key("ngrokGuide.summary.obtainValue"),
                noteKey: "ngrokGuide.summary.obtainNote"),
            Summary(
                titleKey: "ngrokGuide.summary.shareLabel", value: .literal("tcp://host:port"),
                noteKey: "ngrokGuide.summary.shareNote"),
        ],
        checklistTitleKey: "ngrokGuide.checklist.title",
        checklistKeys: ["ngrokGuide.checklist.item1", "ngrokGuide.checklist.item2", "ngrokGuide.checklist.item3"],
        steps: [
            Step(
                badgeKey: "ngrokGuide.step1.badge", titleKey: "ngrokGuide.step1.title",
                blocks: [
                    .text("ngrokGuide.step1.description"),
                    .links([
                        Link(
                            titleKey: "ngrokGuide.step1.button",
                            url: "https://dashboard.ngrok.com/get-started/your-authtoken", isProminent: true)
                    ]),
                    .tip("ngrokGuide.step1.tip", .info),
                ]),
            Step(
                badgeKey: "ngrokGuide.step2.badge", titleKey: "ngrokGuide.step2.title",
                blocks: [
                    .text("ngrokGuide.step2.description1"),
                    .text("ngrokGuide.step2.description2"),
                    .code(
                        "2Axxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxxxxxxxxx",
                        filename: .key("ngrokGuide.summary.obtainValue")),
                    .tip("ngrokGuide.step2.securityWarning", .warning),
                ]),
            Step(
                badgeKey: "ngrokGuide.step3.badge", titleKey: "ngrokGuide.step3.title",
                blocks: [
                    .text("ngrokGuide.step3.description1"),
                    .text("ngrokGuide.step3.description2"),
                    .note("ngrokGuide.step3.addressNote"),
                    .tip("ngrokGuide.step3.tip", .info),
                ]),
        ],
        linkFailedKey: "ngrokGuide.openLinkFailed")
}
