// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

extension CoreClient {
    /// Rewrites the selected backends' server.properties for a proxy network
    /// (OP-SRV-023): `online-mode=false` and ports from 25566, skipping
    /// `port`. Returns each backend's new port; nothing changes on failure.
    public static func configureProxyNetwork(software: String, port: Int, backendServerIDs: [String])
        async throws(CoreError) -> [ProxyBackendPort]
    {
        guard let port = UInt16(exactly: port), port > 0 else {
            throw CoreError(code: "proxy.invalid_port", message: "The proxy port must be 1–65535.", retryable: false)
        }
        return try await detachedCall {
            try await MCVectorCore.configureProxyNetwork(
                software: software, port: port, backendServerIds: backendServerIDs)
        }
    }
}
