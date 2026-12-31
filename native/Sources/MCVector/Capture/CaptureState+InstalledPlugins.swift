// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import MCVectorCore

    extension CaptureState {
        /// Thirty installed plugins in a small window: three from Modrinth (needs the network) and
        /// added files, one with a long name. Then the first one goes off and on again.
        static func verifyInstalledPlugins(app: AppState, feedback: FeedbackCenter) async {
            guard let server = app.servers.first(where: { $0.id == "server-1" }),
                let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                let folder = try? CoreClient.fileEntryURL(serverID: server.id, relative: "plugins")
            else { return check("plugins: setup", false) }
            main.setContentSize(NSSize(width: 1024, height: 768))
            for query in ["LuckPerms", "Chunky", "ViaVersion"] {
                do {
                    let page = try await CoreClient.searchPlugins(
                        PluginSearchInput(
                            source: .modrinth, query: query, software: server.software, gameVersion: server.version,
                            offset: 0, limit: 5, sort: .relevance, category: nil))
                    guard let found = page.items.first else { continue }
                    let preview = try await CoreClient.preparePluginInstall(
                        serverID: server.id, project: PluginProject.modrinth(projectId: found.id))
                    guard let token = preview.token else { continue }
                    _ = try await CoreClient.executePluginInstall(token: token).value()
                } catch {
                    check("plugins: install \(query)", false, error.message)
                }
            }
            let long = "With-A-Very-Long-File-Name-That-Does-Not-Fit-In-A-Small-Window-1.21.10-SNAPSHOT"
            let there = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count ?? 0
            for index in 0..<max(0, 30 - there) {
                let name = index == 0 ? long : "Z-Added-\(index)"
                try? Data(name.utf8).write(to: folder.appending(path: "\(name).jar"))
            }

            let model = app.plugins(for: server)
            PluginsView.capturePreset = .init(tab: .installed)
            app.navigate(to: .plugins)
            let checked = await waitForCaptureCondition(attempts: 200) {
                model.installed.contains { if case .upToDate = $0.plugin.update { true } else { false } }
            }
            check("plugins: update state known", checked, "\(model.installed.count) rows")
            guard let item = model.installed.first(where: { $0.plugin.origin != nil }) else {
                return check("plugins: one from Modrinth", false)
            }
            let icon = await waitForCaptureCondition(attempts: 100) {
                item.plugin.origin.flatMap { model.iconURL(for: $0.project) } != nil
            }
            check("plugins: its own icon", icon)
            let ids = model.installed.map(\.id)
            for enabled in [false, true] {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let now = model.installed.first(where: { $0.id == item.id }) else {
                    return check("plugins: row kept", false)
                }
                await model.toggle(now, feedback: feedback)
                let after = model.installed.first { $0.id == item.id }
                check("plugins: toggled to \(enabled)", after?.plugin.enabled == enabled)
                check("plugins: same rows after it", model.installed.map(\.id) == ids)
                let keeps = if case .upToDate = after?.plugin.update { true } else { false }
                check("plugins: update state kept", keeps)
            }
            for tab in [PluginsTab.browse, .installed, .browse, .installed] {
                try? await Task.sleep(for: .milliseconds(1200))
                model.tab = tab
            }
            try? await Task.sleep(for: .milliseconds(1500))
        }
    }
#endif
