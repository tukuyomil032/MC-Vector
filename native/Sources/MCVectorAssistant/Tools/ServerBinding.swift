// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

/// The server a conversation works on, and the app's control over it. A conversation that
/// starts without a server is bound after `create_server`, so its tools and previews can
/// carry on with the new server without restarting the CLI.
final class ServerBinding: Sendable {
    struct Current: Sendable {
        var serverID: String?
        var control: (any ServerControl)?
    }

    private let state: Mutex<Current>

    init(serverID: String?, control: (any ServerControl)?) {
        state = Mutex(Current(serverID: serverID, control: control))
    }

    var current: Current { state.withLock { $0 } }

    func bind(serverID: String?, control: (any ServerControl)?) {
        state.withLock { $0 = Current(serverID: serverID, control: control) }
    }
}
