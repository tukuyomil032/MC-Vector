// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import Foundation
    import MCVectorCore

    /// Proxy Network and ngrok capture and E2E states. ngrok is the fixture's
    /// stand-in binary (native/scripts/lib/fixture.sh) and the token sits in
    /// the core's memory store (MC_VECTOR_E2E=1), so nothing reaches the
    /// network or the Keychain.
    extension CaptureState {
        static var proxyBuildFinished = false

        static let networkStateIDs: Set<String> = [
            "PROXY-backends-list-selected", "CONFIRM-proxy-build", "CONSOLE-address-ngrok",
            "VERIFY-proxy-build", "VERIFY-ngrok-toggle", "VERIFY-ngrok-token-cancel",
        ]

        /// The settings states that need a running tunnel first.
        static func prepareNgrokSettings(_ id: String) async {
            guard id == "SERVERSETTINGS-ngrok-online" else { return }
            await startStandInTunnel()
        }

        static func networkState(_ id: String, app: AppState, feedback: FeedbackCenter, ngrok: NgrokModel) async {
            switch id {
            case "PROXY-backends-list-selected":
                ProxyView.capturePreset = .selectAll
                app.navigate(to: .proxy)
                try? await Task.sleep(for: .milliseconds(600))
            case "CONFIRM-proxy-build":
                ProxyView.capturePreset = .confirmBuild
                app.navigate(to: .proxy)
                try? await Task.sleep(for: .milliseconds(1_000))
            case "CONSOLE-address-ngrok":
                await startStandInTunnel()
                await ngrok.refresh()
                app.navigate(to: .console)
                // The public address takes its turn after the local one.
                try? await Task.sleep(for: .milliseconds(3_600))
            case "VERIFY-proxy-build":
                await verifyProxyBuild(app: app, feedback: feedback)
            case "VERIFY-ngrok-toggle":
                await verifyNgrokToggle(app: app, feedback: feedback, ngrok: ngrok)
            case "VERIFY-ngrok-token-cancel":
                await verifyNgrokTokenCancel(feedback: feedback, ngrok: ngrok)
            default:
                break
            }
        }

        /// Stores a token in the memory store and starts the stand-in tunnel.
        private static func startStandInTunnel() async {
            try? await CoreClient.setNgrokToken("2Acapture_token")
            try? await CoreClient.startNgrok(port: 25565, serverID: "server-1")
            for _ in 0..<50 {
                if await CoreClient.ngrokSnapshot().url != nil { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        // MARK: E2E

        /// Build Network rewrites the selected backend's server.properties.
        private static func verifyProxyBuild(app: AppState, feedback: FeedbackCenter) async {
            proxyBuildFinished = false
            ProxyView.capturePreset = .build
            app.navigate(to: .proxy)
            var asked = false
            for _ in 0..<100 where !proxyBuildFinished {
                if case .confirm = feedback.modal {
                    asked = true
                    feedback.finishConfirm(true)
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            check("proxy confirm", asked, "Build Network did not ask first")
            check("proxy build", proxyBuildFinished, "the build did not finish")
            let properties =
                (try? String(
                    contentsOf: dataDirectory.appendingPathComponent("servers/server-1/server.properties"),
                    encoding: .utf8)) ?? ""
            check("proxy online-mode", properties.contains("online-mode=false"), properties)
            check("proxy backend port", properties.contains("server-port=25566"), properties)
            let port = app.servers.first { $0.id == "server-1" }?.port
            check("proxy registry port", port == 25566, "port \(String(describing: port))")
        }

        /// The switch starts the tunnel, the address shows, and it is still on
        /// after the settings are read again (the Tauri remount bug).
        private static func verifyNgrokToggle(app: AppState, feedback: FeedbackCenter, ngrok: NgrokModel) async {
            try? await CoreClient.setNgrokToken("2Ae2e_token")
            await ngrok.setOn(true, serverID: "server-1", port: 25565, feedback: feedback)
            for _ in 0..<50 where ngrok.state.url == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            check("ngrok connected", ngrok.state.url == "tcp://0.tcp.jp.ngrok.io:12345", "\(ngrok.state)")
            check("ngrok address", ngrok.shareAddress == "0.tcp.jp.ngrok.io:12345", "\(ngrok.shareAddress ?? "nil")")
            let logged = ngrok.log.contains { $0.contains("started tunnel") }
            check("ngrok log", logged, "\(ngrok.log.suffix(3))")

            // A fresh model reads the running tunnel from the core.
            let fresh = NgrokModel(service: CoreNgrokService())
            await fresh.refresh()
            check("ngrok stays on", fresh.isOn(for: "server-1"), "\(fresh.state)")

            await ngrok.setOn(false, serverID: "server-1", port: 25565, feedback: feedback)
            for _ in 0..<50 where ngrok.state != .stopped {
                try? await Task.sleep(for: .milliseconds(100))
            }
            check("ngrok stopped", ngrok.state == .stopped, "\(ngrok.state)")
            check("ngrok no error", feedback.modal == nil, "an error alert is showing")
        }

        /// Cancelling the token sheet writes nothing and starts nothing.
        private static func verifyNgrokTokenCancel(feedback: FeedbackCenter, ngrok: NgrokModel) async {
            try? await CoreClient.clearNgrokToken()
            await ngrok.setOn(true, serverID: "server-1", port: 25565, feedback: feedback)
            check("ngrok asks for a token", ngrok.tokenSheet != nil, "no token sheet")
            ngrok.tokenSheet = nil
            let status = try? await CoreClient.ngrokTokenStatus()
            check("ngrok token unchanged", status == .missing, "\(String(describing: status))")
            check("ngrok not started", !ngrok.state.isOn, "\(ngrok.state)")
        }

        private static var dataDirectory: URL {
            URL(fileURLWithPath: ProcessInfo.processInfo.environment["MCVECTOR_DATA_DIR"] ?? NSTemporaryDirectory())
        }
    }
#endif
