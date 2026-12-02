// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The ngrok tunnel and its token (OP-NGROK-001..007). The token lives in the
/// Keychain item Tauri uses; it never comes back through these calls.
extension CoreClient {
    /// Missing, present, or the Keychain refused access (not the same as missing).
    public static func ngrokTokenStatus() async throws(CoreError) -> NgrokTokenStatus {
        try await detachedCall { try MCVectorCore.ngrokTokenStatus() }
    }

    public static func setNgrokToken(_ token: String) async throws(CoreError) {
        try await detachedCall { try MCVectorCore.setNgrokToken(token: token) }
    }

    public static func clearNgrokToken() async throws(CoreError) {
        try await detachedCall { try MCVectorCore.clearNgrokToken() }
    }

    /// What the tunnel is doing now, its address and its recent log.
    public static func ngrokSnapshot() async -> NgrokSnapshot {
        await Task.detached(priority: .userInitiated) { MCVectorCore.ngrokSnapshot() }.value
    }

    /// Starts a TCP tunnel to `port`, downloading ngrok first when it is missing.
    public static func startNgrok(port: Int, serverID: String) async throws(CoreError) {
        guard let port = UInt16(exactly: port), port > 0 else {
            throw CoreError(code: "ngrok.invalid_request", message: "The port must be 1–65535.", retryable: false)
        }
        try await detachedCall { try await MCVectorCore.startNgrok(protocol: "tcp", port: port, serverId: serverID) }
    }

    public static func stopNgrok() async throws(CoreError) {
        try await detachedCall { try await MCVectorCore.stopNgrok() }
    }

    public static func subscribeNgrokEvents(_ observer: NgrokEventObserver) {
        MCVectorCore.subscribeNgrokEvents(observer: observer)
    }
}
