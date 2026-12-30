// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The way from no server to one that runs, as a pure state: what the app shows goes in, the step
/// comes out. It never asks what was clicked, so the menu, a shortcut or Cancel lead on as well.
struct SetupGuide: Equatable {
    enum Step: Hashable {
        /// Press Add Server.
        case add
        /// Create one or import a folder.
        case method
        case form(isImport: Bool)
        case creating
        /// The software has no automatic download: the JAR has to be placed by hand.
        case manualJar
        case start
        case eula
        case java
        case downloadingJava
        case booting(isSlow: Bool)
        case crashed
        case done
        /// Optional: how to join from Minecraft.
        case join
    }

    /// What the app shows right now.
    struct Facts: Equatable {
        var sheet: ActiveSheet?
        var isCreating = false
        /// The guided server is in the list.
        var serverExists = true
        var status = "offline"
        var asksEula = false
        var asksJava = false
        var downloadsJava = false
        /// The log said "Done (" since the start.
        var logSaysDone = false
        var secondsBooting: TimeInterval = 0
        /// Since the server last started, asked or downloaded something.
        var secondsIdle: TimeInterval = 0
    }

    /// Paper needs well under a minute; after this the console says more than waiting.
    static let slowBoot: TimeInterval = 90
    /// An answered question needs a moment to become a start; until then it is not a no.
    static let settling: TimeInterval = 0.5

    private(set) var step: Step
    private(set) var serverID: String?
    /// The person said no to something the server needs, or deleted it.
    private(set) var isOver = false

    /// `serverID` is a server that is there already: only the start is left.
    init(serverID: String? = nil, isOnline: Bool = false) {
        self.serverID = serverID
        step = serverID == nil ? .add : isOnline ? .join : .start
    }

    mutating func created(_ id: String, jarInstalled: Bool) {
        guard serverID == nil else { return }
        serverID = id
        step = jarInstalled ? .start : .manualJar
    }

    /// The button on a card that waits for the person.
    mutating func goOn() {
        switch step {
        case .manualJar: step = .start
        case .done: step = .join
        case .join: isOver = true
        default: break
        }
    }

    mutating func advance(_ facts: Facts) {
        guard !isOver else { return }
        guard serverID != nil else {
            step = Self.stepBeforeServer(facts)
            return
        }
        guard facts.serverExists else {
            isOver = true
            return
        }
        switch step {
        case .manualJar, .done, .join: return
        default: break
        }
        if facts.asksEula {
            step = .eula
        } else if facts.asksJava {
            step = .java
        } else if facts.downloadsJava {
            step = .downloadingJava
        } else if ["starting", "online", "restarting"].contains(facts.status) {
            // "online" only says that the process runs; the log says when players can join.
            step = facts.logSaysDone ? .done : .booting(isSlow: facts.secondsBooting >= Self.slowBoot)
        } else {
            stopped(facts)
        }
    }

    private mutating func stopped(_ facts: Facts) {
        let hasSettled = facts.secondsIdle >= Self.settling
        switch step {
        // Closed without agreeing.
        case .eula, .java: isOver = hasSettled
        case .booting: if facts.status == "crashed" || hasSettled { step = .crashed }
        case .crashed: break
        default: step = .start
        }
    }

    private static func stepBeforeServer(_ facts: Facts) -> Step {
        if facts.isCreating { return .creating }
        return switch facts.sheet {
        case .addServerChoice: .method
        case .addServer: .form(isImport: false)
        case .importServer: .form(isImport: true)
        default: .add
        }
    }
}

extension SetupGuide.Step {
    /// The card's texts are `onboarding.guide.<name>.title` and `.text`; nil shows no card.
    var name: String? {
        switch self {
        case .add: "add"
        case .method: "method"
        case .form(let isImport): isImport ? "import" : "create"
        case .creating: nil
        case .manualJar: "manualJar"
        case .start: "start"
        case .eula: "eula"
        case .java: "java"
        case .downloadingJava: "downloadingJava"
        case .booting(let isSlow): isSlow ? "bootingSlow" : "booting"
        case .crashed: "crashed"
        case .done: "done"
        case .join: "join"
        }
    }
}
