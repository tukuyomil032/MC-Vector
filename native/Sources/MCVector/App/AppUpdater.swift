// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Observation
import Sparkle

@MainActor
@Observable
final class AppUpdater: NSObject, SPUUpdaterDelegate {
    private(set) var canCheck = false
    private(set) var isChecking = false
    private(set) var automaticallyChecksForUpdates = false
    private(set) var lastCheck: Date?
    private(set) var error: CoreError?

    private(set) var storedChannel: UpdateChannel

    var channel: UpdateChannel {
        get { storedChannel }
        set { saveChannel(newValue) }
    }

    @ObservationIgnored private var updaterController: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var automaticChecksObservation: NSKeyValueObservation?
    @ObservationIgnored private var sessionObservation: NSKeyValueObservation?

    override convenience init() {
        let storedValue = try? CoreClient.appSettings().updateChannel
        let signingKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        self.init(signingKey: signingKey, storedChannel: storedValue)
    }

    init(signingKey: String?, storedChannel: String?) {
        self.storedChannel = UpdateChannel(storedValue: storedChannel)
        super.init()

        guard AppUpdaterHelpers.hasSigningKey(signingKey) else { return }

        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        updaterController = controller
        lastCheck = controller.updater.lastUpdateCheckDate
        automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        observeUpdaterState(controller.updater)
        controller.startUpdater()
    }

    func checkForUpdates() {
        guard canCheck, let updaterController else { return }
        isChecking = true
        updaterController.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ isEnabled: Bool) {
        guard let updater = updaterController?.updater,
            updater.automaticallyChecksForUpdates != isEnabled
        else { return }

        updater.automaticallyChecksForUpdates = isEnabled
        automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
    }

    func relativeLastCheck(now: Date = .now) -> String? {
        AppUpdaterHelpers.relativeLastCheck(
            date: lastCheck,
            now: now,
            locale: Locale(identifier: L10n.language)
        )
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        let latestValue = try? CoreClient.appSettings().updateChannel
        let currentChannel = UpdateChannel(storedValue: latestValue ?? storedChannel.rawValue)
        if storedChannel != currentChannel {
            storedChannel = currentChannel
        }
        return currentChannel.sparkleAllowedChannels
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        isChecking = false
        lastCheck = updater.lastUpdateCheckDate
        canCheck = updater.canCheckForUpdates
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        isChecking = false
        lastCheck = updater.lastUpdateCheckDate
        canCheck = updater.canCheckForUpdates
    }

    private func saveChannel(_ newValue: UpdateChannel) {
        guard newValue != storedChannel else { return }

        do throws(CoreError) {
            try CoreClient.setUpdateChannel(newValue.rawValue)
            storedChannel = newValue
            error = nil
            updaterController?.updater.resetUpdateCycleAfterShortDelay()
        } catch {
            self.error = error
        }
    }

    private func observeUpdaterState(_ updater: SPUUpdater) {
        canCheckObservation = updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new],
            changeHandler: { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.canCheck = value
                }
            }
        )
        automaticChecksObservation = updater.observe(
            \.automaticallyChecksForUpdates,
            options: [.initial, .new],
            changeHandler: { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.automaticallyChecksForUpdates = value
                }
            }
        )
        sessionObservation = updater.observe(
            \.sessionInProgress,
            options: [.initial, .new],
            changeHandler: { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.isChecking = value
                }
            }
        )
    }
}
