// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Observation

/// One server's Files state: FilesKit's model, and what only this app has, the
/// open file and Check Format. The window toolbar and the view share it, so it
/// lives in AppState rather than in the view.
@MainActor
@Observable
final class FilesHost {
    let serverID: String
    let model: FilesModel
    /// The file in the editor or the NBT viewer; nil shows the folder.
    var openedFile: OpenedFile?
    /// A file to open once its folder is listed (capture presets).
    var pendingOpen: String?
    /// Check Format's problems, shown as a sheet.
    var validationReport: FilesValidationReport?
    /// Set by the view, for the model too.
    var feedback: FeedbackCenter? {
        didSet { model.feedback = feedback }
    }

    init(serverID: String, serverName: @escaping () -> String = { "" }) {
        self.serverID = serverID
        let opener = Opener()
        model = FilesModel(
            provider: MCVectorFileSystem(serverID: serverID),
            configuration: FilesConfiguration(
                rootID: serverID, rootTitle: serverName, rootSymbol: "server.rack",
                rootName: { L10n.t("native.files.root") },
                language: { L10n.language },
                icons: MinecraftIcons.resolver, extraKinds: [MinecraftIcons.kind],
                onOpenFile: { opener.host?.open($0) }))
        opener.host = self
    }

    /// The model is made before `self` exists, so it reaches the host through this.
    private final class Opener {
        weak var host: FilesHost?
    }

    private func open(_ request: FilesOpenRequest) {
        openedFile = OpenedFile(
            relative: request.path, name: request.name, size: request.size, line: request.line)
    }

    /// Opens the file a capture preset asked for, once its folder is listed.
    func openPendingFile() {
        guard let name = pendingOpen, model.items.contains(where: { $0.name == name }) else { return }
        pendingOpen = nil
        model.open(name)
    }
}

extension FilesModel {
    /// The server these files belong to: FilesHost makes the model with it.
    var serverID: String { configuration.rootID }
}
