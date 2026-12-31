// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import MCVectorCore

    extension CaptureState {
        /// PROXY-live-velocity: creates a Velocity server the way the app does, puts the jar
        /// from LIVE_VELOCITY_JAR in its folder and starts it with the real Java. Reports what
        /// the proxy guide depends on: the EULA question, the files made and the port used.
        /// Not part of the E2E suite, as the app does not download the jar.
        static func verifyRealVelocity(app: AppState, runtime: ServerRuntime) async {
            guard let jar = ProcessInfo.processInfo.environment["LIVE_VELOCITY_JAR"] else {
                signal("[velocity] skipped: LIVE_VELOCITY_JAR is not set")
                return
            }
            let port = 25_595
            do throws(CoreError) {
                let created = try await CoreClient.createServer(
                    NewServerInput(
                        operationId: UUID().uuidString.lowercased(), name: "Proxy", profileName: nil,
                        groupName: nil, software: "Velocity", version: "4.4.2-SNAPSHOT", port: UInt32(port),
                        memoryGb: 1, templateId: nil, importToken: nil
                    )
                ) { _ in }
                let id = created.server.id
                let folder = URL(fileURLWithPath: created.server.path)
                signal("[velocity] created jar=\(created.jarInstalled) files=\(files(in: folder))")
                await app.reloadServers()
                app.selectedServerID = id
                app.navigate(to: .console)
                try? FileManager.default.copyItem(
                    at: URL(fileURLWithPath: jar), to: folder.appendingPathComponent("server.jar"))

                await runtime.start(id)
                signal(
                    "[velocity] without the EULA: status=\(runtime.status(of: id)) asks=\(runtime.pendingEula != nil)")
                try CoreClient.acceptServerEula(id: id)
                await runtime.resumeAfterEula()
                let done = await waitForLog("Done (", server: id, runtime: runtime, seconds: 60)
                check("velocity done", done, runtime.status(of: id))
                check("velocity.toml", files(in: folder).contains("velocity.toml"))
                check("forwarding.secret", files(in: folder).contains("forwarding.secret"))
                signal("[velocity] files=\(files(in: folder))")
                for line in (runtime.logs[id] ?? []).suffix(25) { signal("[velocity] log \(line.text)") }
                let config = try? String(
                    contentsOf: folder.appendingPathComponent("velocity.toml"), encoding: .utf8)
                for line in config?.split(separator: "\n") ?? [] where !line.hasPrefix("#") {
                    signal("[velocity] toml \(line)")
                }
                // Velocity reads only velocity.toml, so the port chosen in the app has no effect.
                signal("[velocity] uses the app's port=\(config?.contains(":\(port)\"") == true)")
                await runtime.stop(id)
                check("offline after stop", runtime.status(of: id) == "offline", runtime.status(of: id))
            } catch {
                check("real velocity", false, "\(error.code) \(error.message)")
            }
        }

        private static func files(in folder: URL) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        }

        private static func waitForLog(
            _ text: String, server id: String, runtime: ServerRuntime, seconds: Int
        ) async -> Bool {
            for _ in 0..<(seconds * 2) {
                if runtime.logs[id]?.contains(where: { $0.text.contains(text) }) == true { return true }
                if runtime.status(of: id) == "crashed" { return false }
                try? await Task.sleep(for: .milliseconds(500))
            }
            return false
        }
    }
#endif
