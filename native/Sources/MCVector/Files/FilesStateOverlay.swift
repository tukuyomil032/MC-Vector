// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Loading, empty-folder and no-match states drawn over any Files view, and
/// the highlight while Finder files are dragged in.
struct FilesStateOverlay: View {
    let model: FilesModel
    var isDropTargeted = false

    var body: some View {
        ZStack {
            switch Self.state(
                isLoading: model.isLoading, hasItems: !model.items.isEmpty, hasVisibleRows: !model.visibleRows.isEmpty,
                isFiltering: !model.filter.isEmpty)
            {
            case .loading:
                ProgressView(L10n.t("files.loading"))
            case .emptyFolder:
                ContentUnavailableView(L10n.t("files.emptyFolder"), systemImage: "folder")
                    .allowsHitTesting(false)
            case .noMatches:
                ContentUnavailableView(L10n.t("native.files.noMatches"), systemImage: "magnifyingglass")
                    .allowsHitTesting(false)
            case nil:
                EmptyView()
            }
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .bottom) {
                        Label(L10n.t("files.dropHint"), systemImage: "square.and.arrow.down")
                            .padding(10)
                            .background(.regularMaterial, in: Capsule())
                            .padding(16)
                    }
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    enum State: Equatable { case loading, emptyFolder, noMatches }

    /// The spinner only while a first load has nothing yet (a reload keeps
    /// the old rows); empty or no-match once loaded; nil when rows show.
    nonisolated static func state(isLoading: Bool, hasItems: Bool, hasVisibleRows: Bool, isFiltering: Bool) -> State? {
        if isLoading && !hasItems { return .loading }
        guard !hasVisibleRows, !isLoading else { return nil }
        return isFiltering ? .noMatches : .emptyFolder
    }
}
