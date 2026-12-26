// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import FilesKit
    import MCVectorCore
    import SwiftUI

    /// Files parts. Written for `--fixture release`, whose server looks like one in use, and
    /// sized for a card's tiles: about 500 pt in a side column, 680 pt in the middle one
    /// (files-columns is wider, to be cut after its third column).
    @available(macOS 26, *)
    extension PartsCatalog {
        static var filesParts: [UIPart] {
            [
                browser(
                    "files-list", "List", width: 500, height: 370, .init(viewMode: .list, grouping: FilesGrouping.none)),
                browser(
                    "files-columns", "Columns, three folders deep", width: 950, height: 236,
                    .init(viewMode: .columns)
                ) { model in
                    // One folder at a time, as clicks do.
                    model.navigate(to: ["plugins"])
                    try? await Task.sleep(for: .milliseconds(500))
                    model.navigate(to: ["plugins", "LuckPerms"])
                },
                browser(
                    "files-grouped", "Icons, grouped by kind", width: 540, height: 342,
                    .init(viewMode: .icons, grouping: .kind)),
                browser(
                    "files-gallery", "Gallery, a picture", width: 640, height: 420,
                    .init(selection: ["server-icon.png"], viewMode: .gallery)),
                browser(
                    "files-world", "Gallery, a world's facts", width: 500, height: 500,
                    .init(selection: ["world"], viewMode: .gallery)),
                browser(
                    "files-info", "Get Info", method: .popover, width: 500, height: 290,
                    .init(selection: ["bukkit.yml"], viewMode: .list, grouping: FilesGrouping.none)
                ) { $0.infoTarget = "bukkit.yml" },
                UIPart(
                    id: "files-rename", group: "Files", title: "Rename sheet",
                    method: .window, width: 400, backdrop: true
                ) { context in
                    let files = context.app.files(for: try await context.server().id)
                    files.feedback = context.feedback
                    Task { await files.model.rename("server.properties") }
                    for _ in 0..<100 {
                        if case .prompt(let request) = context.feedback.modal {
                            return AnyView(PromptSheet(request: request) { _ in })
                        }
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    throw PartsError.noImage
                },
            ]
        }

        /// The Files view opened with `preset`; `act` runs once its folder is listed.
        private static func browser(
            _ id: String, _ title: String, method: UIPart.Method = .window, width: CGFloat, height: CGFloat,
            _ preset: FilesView.CapturePreset, act: (@MainActor (FilesModel) async -> Void)? = nil
        ) -> UIPart {
            UIPart(
                id: id, group: "Files", title: title, method: method, width: width, height: height, backdrop: true
            ) { context in
                view(of: try await context.server(), in: context, preset, act: act)
            }
        }

        private static func view(
            of server: ServerProfile, in context: PartsContext, _ preset: FilesView.CapturePreset,
            act: (@MainActor (FilesModel) async -> Void)? = nil
        ) -> AnyView {
            let model = context.app.files(for: server.id).model
            model.infoTarget = nil
            FilesView.capturePreset = preset
            return AnyView(
                FilesView(serverID: server.id)
                    .environment(context.app)
                    .environment(context.feedback)
                    .task {
                        try? await Task.sleep(for: .milliseconds(900))
                        await act?(model)
                    })
        }
    }
#endif
