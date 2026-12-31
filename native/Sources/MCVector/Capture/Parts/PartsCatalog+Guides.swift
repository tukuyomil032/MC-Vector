// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import MCVectorCore
    import SwiftUI

    /// Beta 6: the proxy guide's drawing and files, the setup guide, and the screens that changed
    /// with them. Written for `--fixture release`.
    @available(macOS 26, *)
    extension PartsCatalog {
        static var guideParts: [UIPart] {
            ProxyGuideScene.allCases.map(proxyScene) + [
                UIPart(
                    id: "guide-start", group: "Guides", title: "Setup guide: the card at the Start button",
                    method: .window, width: SetupGuideCard.width + 60
                ) { _ in
                    guard let content = GuideCardContent(step: .start, canPressStart: true, address: "") else {
                        throw PartsError.noImage
                    }
                    return AnyView(SetupGuideCard(content: content, perform: { _ in }).padding(30))
                },
                UIPart(
                    id: "guide-files", group: "Guides", title: "Proxy guide: velocity.toml to copy",
                    method: .window, width: 232
                ) { _ in
                    guard let file = ProxyGuideScene.connect.page.files.first else { throw PartsError.noImage }
                    return AnyView(GuideCodeBlock(code: file.code, filename: file.name))
                },
                UIPart(
                    id: "settings-about", group: "Settings", title: "About, with the guides to replay",
                    method: .window, width: 272, height: 640, backdrop: true
                ) { context in
                    AnyView(
                        AboutPane()
                            .environment(context.app)
                            .environment(context.updater)
                            .environment(context.assistant)
                            .environment(context.runtime)
                            .environment(OnboardingCoordinator()))
                },
                UIPart(
                    id: "backup-create", group: "Backups", title: "Create Backup, name left empty",
                    method: .window, width: 480, height: 404, backdrop: true
                ) { context in
                    let server = try await context.server()
                    return AnyView(
                        CreateBackupSheet(model: BackupsModel(serverID: server.id), serverName: server.name)
                            .environment(context.feedback))
                },
                UIPart(
                    id: "plugins-card-tilt", group: "Plugins", title: "Plugin card tilted toward the pointer",
                    method: .window, width: 400, backdrop: true
                ) { context in
                    let model = try await context.pluginResults(query: "LuckPerms")
                    guard let item = model.results.first else { throw PartsError.noImage }
                    return AnyView(
                        PluginCard(item: item, isSelected: false, progress: nil, installed: nil) {}
                            .environment(\.glassScriptedPointer, UnitPoint(x: 0.95, y: 0.1))
                            .padding(24))
                },
                UIPart(
                    id: "plugins-install", group: "Plugins", title: "Install confirmation",
                    method: .window, width: 460, backdrop: true
                ) { context in
                    let model = try await context.pluginResults(query: "Chunky")
                    guard let item = model.results.first else { throw PartsError.noImage }
                    await model.install(item, feedback: context.feedback)
                    guard let pending = model.pendingInstall else { throw PartsError.noPreview("install") }
                    return AnyView(
                        PluginInstallSheet(model: model, pending: pending).environment(context.feedback))
                },
            ]
        }

        /// The drawing at the moment that explains the scene best, as with Reduce Motion.
        private static func proxyScene(_ scene: ProxyGuideScene) -> UIPart {
            let size = ProxyGuideLayout.size
            return UIPart(
                id: "proxy-scene-\(scene.rawValue + 1)", group: "Guides",
                title: "Proxy guide: scene \(scene.rawValue + 1)",
                method: .window, width: size.width + 40, height: size.height + 30, backdrop: true
            ) { _ in
                AnyView(ProxyGuideStage(frame: ProxyGuideTimeline.frame(scene, at: scene.stillTime)))
            }
        }
    }
#endif
