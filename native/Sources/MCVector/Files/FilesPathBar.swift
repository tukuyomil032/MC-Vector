// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Finder's path bar under the list: the server, then each folder down to the
/// current one; clicking a part opens it. The current folder carries the
/// result of folder actions (FileActivityBubble).
struct FilesPathBar: View {
    @Bindable var model: FilesModel
    let serverName: String

    var body: some View {
        let parts = Self.parts(serverName: serverName, path: model.path)
        HStack(spacing: 4) {
            ForEach(Array(parts.enumerated()), id: \.offset) { depth, name in
                if depth > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                part(name, depth: depth, isCurrent: depth == parts.count - 1)
            }
            Spacer(minLength: 8)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("files.breadcrumb.label"))
    }

    @ViewBuilder
    private func part(_ name: String, depth: Int, isCurrent: Bool) -> some View {
        let button = Button {
            model.navigate(to: Self.target(of: depth, in: model.path))
        } label: {
            Label(name, systemImage: depth == 0 ? "server.rack" : "folder.fill")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isCurrent ? .primary : .secondary)
        // The current folder keeps its full name; the others shrink first.
        .layoutPriority(isCurrent ? 1 : 0)
        if isCurrent {
            button.popover(isPresented: folderActivityShown, arrowEdge: .top) {
                if let activity = model.activity { FileActivityBubble(activity: activity) }
            }
        } else {
            button
        }
    }

    private var folderActivityShown: Binding<Bool> {
        Binding(
            get: { model.activity?.anchor == .folder },
            set: { shown in
                if Self.clearsActivity(shown: shown, model.activity) { model.activity = nil }
            }
        )
    }

    /// The server, then each folder of the path.
    nonisolated static func parts(serverName: String, path: [String]) -> [String] {
        [serverName] + path
    }

    /// Clicking the part at `depth` opens the folder it names (0 = the server's root).
    nonisolated static func target(of depth: Int, in path: [String]) -> [String] {
        Array(path.prefix(depth))
    }

    /// Closing the folder bubble clears a finished folder activity; one still
    /// running, or anchored elsewhere, stays.
    static func clearsActivity(shown: Bool, _ activity: FileActivity?) -> Bool {
        !shown && activity?.anchor == .folder && activity?.state == .done
    }
}
