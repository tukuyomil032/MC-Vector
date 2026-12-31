// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import OSLog
import Observation

/// Shows the new features once after an update, and remembers that they were seen.
@MainActor
@Observable
final class WhatsNewCoordinator {
    private enum Stage {
        case idle, loading
        case ready(WhatsNewRelease, [WhatsNewItem])
        /// Nothing to show in this launch.
        case nothing
    }

    @ObservationIgnored private var stage = Stage.idle
    /// Why the recordings did not arrive. The person is not told: the next launch tries again.
    @ObservationIgnored private(set) var failure: (any Error)?
    @ObservationIgnored private var traces: WhatsNewRules.Traces
    @ObservationIgnored private let current: AppVersion?
    @ObservationIgnored private let releases: [WhatsNewRelease]
    @ObservationIgnored private let media: WhatsNewMedia
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isAutomated: Bool
    @ObservationIgnored private let window = WhatsNewWindow()

    /// Create it before `AppUpdater`: Sparkle leaves its trace as soon as it starts.
    init(
        version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        releases: [WhatsNewRelease] = WhatsNewContent.bundled(), media: WhatsNewMedia = WhatsNewMedia(),
        defaults: UserDefaults = .standard,
        isAutomated: Bool = OnboardingRules.isAutomated(
            environment: ProcessInfo.processInfo.environment, arguments: CommandLine.arguments)
    ) {
        current = version.flatMap(AppVersion.init)
        self.releases = releases
        self.media = media
        self.defaults = defaults
        self.isAutomated = isAutomated
        traces = WhatsNewRules.Traces(
            seenVersion: defaults.string(forKey: WhatsNewRules.seenVersionKey),
            tourVersion: defaults.integer(forKey: OnboardingRules.tourVersionKey),
            sparkleLaunched: defaults.bool(forKey: WhatsNewRules.sparkleLaunchedKey))
    }

    /// Whether the cleaning up and the download have come to an end, one way or the other.
    var isSettled: Bool {
        switch stage {
        case .idle, .loading: false
        case .ready, .nothing: true
        }
    }

    /// Call at every launch, whatever else opens in it: gets the recordings if there is something
    /// to show, and deletes the ones an earlier launch left behind.
    func prepare(mayHaveServers: Bool) {
        // Automated runs share the defaults of the person whose Mac they run on.
        guard case .idle = stage, !isAutomated, let current else { return }
        traces.mayHaveServers = mayHaveServers
        if traces.isFirstInstall { remember(current) }
        let seen = traces.seenVersion.flatMap(AppVersion.init)
        let version = WhatsNewRules.version(current: current, seen: seen, described: releases.map(\.version))
        let release = releases.first { $0.version == version }
        stage = .loading
        let media = media
        let language = L10n.language
        Task {
            await Task.detached(priority: .utility) { media.removeAll(except: version) }.value
            guard let release else {
                stage = .nothing
                return
            }
            do {
                stage = .ready(release, try await media.items(of: release, language: language))
            } catch {
                WhatsNewContent.log.error(
                    "The recordings of \(release.version, privacy: .public) did not arrive: \(error, privacy: .public)")
                failure = error
                stage = .nothing
            }
        }
    }

    /// Opens the window as soon as the recordings are there. Not at all in this launch when that
    /// takes longer than `limit`, or when it would interrupt the person: then at the next one.
    func showWhenReady(
        within limit: Duration = .seconds(10), over parent: @escaping () -> NSWindow?,
        moment: @escaping () -> WhatsNewMoment
    ) async {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            switch stage {
            case .idle, .nothing: return
            case .loading: break
            case .ready(let release, let items):
                let now = moment()
                if now.isBusy { return }
                if now.isInFront {
                    window.present(
                        version: release.version.description, items: items, changes: release.changes, over: parent(),
                        onClose: { [weak self] in self?.finish() })
                    return
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
    }

    /// The tour or the guide was asked for while the window is open.
    func close() { window.close() }

    /// Seen, however it was closed. Quitting the app with the window open is not: it opens again.
    func finish() {
        stage = .nothing
        if let current { remember(current) }
        let media = media
        Task.detached(priority: .utility) { media.removeAll() }
    }

    /// Going back to an older version does not bring its features back.
    private func remember(_ version: AppVersion) {
        if let seen = traces.seenVersion.flatMap(AppVersion.init), seen >= version { return }
        traces.seenVersion = version.description
        defaults.set(version.description, forKey: WhatsNewRules.seenVersionKey)
    }
}
