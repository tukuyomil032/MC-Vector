// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import FilesKit
    import SwiftUI

    /// FilesKit's browser with this app's additions, on a sample server folder
    /// made in the temporary directory, so nothing a try-out does reaches a server.
    struct FilesSampleWindow: View {
        static let windowID = "playground.files"

        static let model = makeModel()

        private static func makeModel() -> FilesModel {
            guard let provider = try? LocalFileSystem(root: makeFolder()) else {
                preconditionFailure("The temporary directory cannot be written")
            }
            return FilesModel(
                provider: provider,
                configuration: FilesConfiguration(
                    rootID: "sample", rootTitle: { "Survival" }, rootSymbol: "server.rack",
                    rootName: { L10n.t("native.files.root") },
                    preferences: FilesPreferences(prefix: "playground.files."), language: { L10n.language },
                    icons: MinecraftIcons.resolver, extraKinds: [MinecraftIcons.kind], onOpenFile: { _ in }))
        }

        var body: some View {
            FilesBrowser(model: Self.model)
                .filesFacts { entry, _ in
                    guard entry.name == "world" else { return [] }
                    return [FilesFact(title: L10n.t("native.world.seed"), value: "12345")]
                }
                .filesActions([
                    FilesAction(
                        id: "validate", title: L10n.t("native.files.toolbarValidate"), symbol: "checkmark.seal",
                        isEnabled: FilesHost.canValidate, run: { _ in })
                ])
                .filesOverflowMenu {
                    Button(L10n.t("server.actions.start"), systemImage: "play.fill") {}
                    Button(L10n.t("server.actions.stop"), systemImage: "stop.fill") {}
                }
                .frame(minWidth: 640, minHeight: 520)
        }

        private static func makeFolder() -> URL {
            let root = FileManager.default.temporaryDirectory.appending(path: "MCVector-FilesSample")
            let files = [
                "server.properties": "motd=Hello\nserver-port=25565\n", "bukkit.yml": "settings:\n  allow-end: true\n",
                "ops.json": "[]\n", "logs/latest.log": "Done\n", "plugins/Essentials/config.yml": "locale: ja\n",
                "world/region/readme.txt": "Regions\n",
            ]
            for (path, text) in files {
                let url = root.appending(path: path)
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data(text.utf8).write(to: url)
            }
            return root
        }
    }
#endif
