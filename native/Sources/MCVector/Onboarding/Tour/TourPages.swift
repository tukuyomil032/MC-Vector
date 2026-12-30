// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The pages of the welcome tour, in order. Every page has a headline and a line of explanation;
/// what is above them is a loop recorded from the app or something to choose from.
enum TourPage: String, CaseIterable, Identifiable, Sendable {
    case welcome, server, plugins, files, editor, backups, assistant, mark, providers, models, ready

    /// What a page shows above its headline.
    enum Exhibit: Hashable, Sendable {
        case film(TourPage)
        case appIcon
        case marks
        /// The AI choice and the models of the chosen ones: the same icons stay for both pages.
        case providers
        case gathering
    }

    var id: String { rawValue }
    var titleKey: String { "onboarding.tour.\(rawValue).title" }
    var textKey: String { "onboarding.tour.\(rawValue).text" }

    var exhibit: Exhibit {
        switch self {
        case .welcome: .appIcon
        case .server, .plugins, .files, .editor, .backups, .assistant: .film(self)
        case .mark: .marks
        case .providers, .models: .providers
        case .ready: .gathering
        }
    }

    /// The pages to show. Without any AI there are no models to choose.
    static func shown(hasAI: Bool) -> [TourPage] { allCases.filter { $0 != .models || hasAI } }

    /// The page's loop (native/scripts/tour-videos.sh), in the app's language or else in English.
    func video(language: String, in bundle: Bundle = .main) -> URL? {
        [language, "en"].lazy
            .compactMap { bundle.url(forResource: "\(rawValue)-\($0)", withExtension: "mp4", subdirectory: "Tour") }
            .first
    }
}

/// Something of the app that travels from one page to the next.
enum TourItem: Hashable, Sendable {
    case appIcon, plugin, pluginsFolder, configFile, archive, mark

    /// What a page hands to the one after it; going back, it travels the other way.
    static func between(_ first: TourPage, _ second: TourPage) -> TourItem? {
        let pages = TourPage.allCases
        guard let one = pages.firstIndex(of: first), let other = pages.firstIndex(of: second) else { return nil }
        switch pages[min(one, other)] {
        case .welcome: return .appIcon
        case .server: return .plugin
        case .plugins: return .pluginsFolder
        case .files: return .configFile
        case .editor: return .archive
        case .backups: return .mark
        // The next page begins with its own icons coming out of the middle.
        case .assistant, .mark, .providers, .models, .ready: return nil
        }
    }
}
