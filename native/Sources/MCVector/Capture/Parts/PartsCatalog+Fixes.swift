// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import MCVectorCore
    import SwiftUI

    /// 1.0.1: the screens of what it fixes. Written for `--fixture release`.
    @available(macOS 26, *)
    extension PartsCatalog {
        static var fixParts: [UIPart] {
            [
                UIPart(
                    id: "settings-restart", group: "Settings", title: "Automatic restart after a crash",
                    method: .window, width: 460, height: 400, backdrop: true
                ) { context in
                    let model = GeneralSettingsModel(serverID: try await context.server().id)
                    await model.reload()
                    model.draft?.autoRestartOnCrash = true
                    return AnyView(
                        GeneralSettingsPage(page: .automation, model: model)
                            .environment(context.app)
                            .environment(context.feedback))
                },
                UIPart(
                    id: "import-server", group: "Servers", title: "Import: what was found in the folder",
                    method: .window, width: 520, backdrop: true
                ) { context in
                    let model = ImportServerModel()
                    await model.choose(folder: try folderToImport())
                    if let failure = model.failure { throw failure }
                    guard model.softwareWasDetected else { throw PartsError.noPreview("import") }
                    return AnyView(
                        ImportServerSheet(model: model)
                            .environment(context.app)
                            .environment(context.feedback)
                            .environment(OnboardingCoordinator()))
                },
                UIPart(
                    id: "server-memory", group: "Servers", title: "Port and memory, with the most memory",
                    method: .window, width: 420, backdrop: true
                ) { _ in
                    AnyView(
                        Form {
                            PortMemorySection(
                                portText: .constant(ServerNumbers.defaultPort),
                                memoryText: .constant(String(ServerNumbers.memoryRange.upperBound)))
                        }
                        .formStyle(.grouped)
                        .fixedSize(horizontal: false, vertical: true))
                },
                UIPart(
                    id: "ngrok-keychain", group: "Settings", title: "The Keychain refused the ngrok token",
                    method: .window, width: 380
                ) { _ in
                    AnyView(
                        InlineErrorBanner(
                            title: L10n.t("native.ngrok.saveFailed"), message: L10n.t("native.ngrok.keychainDenied")
                        )
                        .background(
                            Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 8, style: .continuous)))
                },
                alertPart("quit-running", "Quit while a server runs") { QuitConfirmation.runningServers },
                alertPart("quit-settings", "Quit with unsaved server settings") { QuitConfirmation.unsavedSettings },
            ]
        }

        private static func alertPart(
            _ id: String, _ title: String, _ alert: @escaping @MainActor () -> NSAlert
        ) -> UIPart {
            UIPart(id: id, group: "Quitting", title: title, method: .alert, width: 260, alert: alert) { _ in
                AnyView(EmptyView())
            }
        }

        /// A server folder as someone brings it along: the JAR still has the name of its download.
        private static func folderToImport() throws -> URL {
            // Next to the run's data: an import refuses the temporary folder, which is behind a link.
            let folder = CaptureState.importSource("friends-server")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, text) in [
                ("paper-1.21.4-123.jar", "jar"), ("eula.txt", "eula=true\n"),
                ("server.properties", "server-port=25570\n"),
            ] {
                try Data(text.utf8).write(to: folder.appending(path: name))
            }
            return folder
        }
    }
#endif
