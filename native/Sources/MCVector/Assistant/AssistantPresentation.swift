// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import Observation
import SwiftUI

/// Where the AI assistant shows: the right-hand panel of the main window or its own window.
enum AssistantPlacement: String, CaseIterable, Identifiable, Sendable {
    case panel
    case window

    var id: String { rawValue }

    /// The other place, for the switch button.
    var other: AssistantPlacement { self == .panel ? .window : .panel }
}

/// Whether the assistant is open and where. The default place comes from Settings; the
/// switch button moves it to the other place for now, and pressing it again goes back.
@MainActor @Observable
final class AssistantPresentation {
    static let placementKey = "assistant.placementDefault"

    /// The assistant is showing (in its panel or its window).
    var isOpen = false
    /// Set while the user has switched away from the default place; nil means the default.
    private(set) var temporaryPlacement: AssistantPlacement?

    /// The assistant's settings, one instance for the whole app: the Settings page and every
    /// conversation read and change the same values.
    let settings: AssistantSettings
    /// The live conversations (`AssistantSessions`, macOS 26 only), made on first use and shared
    /// by the panel and the window so moving between them keeps the chat.
    @ObservationIgnored var sessionsStorage: AnyObject?
    @ObservationIgnored private var madeSettingsModel: AssistantModel?

    init(defaults: UserDefaults = .standard) {
        settings = AssistantSettings(defaults: defaults)
    }

    /// The model the Settings pages read (they are Droppy Code's own pages): the shared
    /// settings and the CLIs' model catalogs, with no conversation of its own.
    var settingsModel: AssistantModel {
        if let madeSettingsModel { return madeSettingsModel }
        let made = AssistantModel(settings: settings, persistenceEnabled: false, threads: [])
        madeSettingsModel = made
        return made
    }

    /// The place chosen in Settings.
    var defaultPlacement: AssistantPlacement {
        get { settings.placementDefault == .window ? .window : .panel }
        set { settings.placementDefault = newValue == .window ? .window : .panel }
    }

    /// Where the assistant is right now.
    var placement: AssistantPlacement { temporaryPlacement ?? defaultPlacement }

    var showsPanel: Bool { isOpen && placement == .panel }
    var showsWindow: Bool { isOpen && placement == .window }

    /// The toolbar's open/close button.
    func toggleOpen() {
        Self.snapping {
            isOpen.toggle()
            if !isOpen { temporaryPlacement = nil }
        }
    }

    /// Opens, closes and moves the assistant without animating the panel. The panel's toolbar
    /// item gives it its own part of the window toolbar; added or removed while the panel
    /// slid, the window's layout sometimes never settled and AppKit stopped the app.
    static func snapping(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    /// The switch button: to the other place for now, or back to the default.
    func switchPlacement() {
        Self.snapping {
            isOpen = true
            temporaryPlacement = temporaryPlacement == nil ? defaultPlacement.other : nil
        }
    }

    /// The assistant's window was closed by the user.
    func windowClosed() {
        guard placement == .window else { return }
        if temporaryPlacement == .window {
            // Switched out for now: closing the window brings it back to its default panel.
            temporaryPlacement = nil
        } else {
            isOpen = false
        }
    }
}
