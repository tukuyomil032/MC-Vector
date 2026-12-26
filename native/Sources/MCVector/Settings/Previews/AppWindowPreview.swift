// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import GlassKit
import SwiftUI

/// The screen the settings preview shows: the one whose look was last
/// pointed at or changed.
enum PreviewScreen: Equatable, Sendable {
    case backups, plugins, files

    var route: AppRoute {
        switch self {
        case .backups: .backups
        case .plugins: .plugins
        case .files: .files
        }
    }
}

extension View {
    /// Resting the pointer on this settings row shows `screen` in the preview.
    func previews(_ screen: PreviewScreen, in shown: Binding<PreviewScreen>) -> some View {
        onHover { if $0 { shown.wrappedValue = screen } }
    }
}

/// The display choices the preview draws with.
struct PreviewLooks: Equatable {
    var backupsLayout: BackupsLayout = .cards
    var pluginsPaging: PluginsPaging = .infinite
    var pluginsHeader: PluginsHeaderLayout = .fallback
    var filesViewMode: FilesViewMode = .list
    var fileIcons: FileIconStyle = .color
    var folderIcons: FileIconStyle = .color
}

/// MC-Vector's window in miniature on a desktop backdrop, drawn with the
/// current settings: its words follow the language, and the screen whose look
/// is being chosen shows that look (Snapzy's capture preview).
struct AppWindowPreview: View {
    let screen: PreviewScreen
    let looks: PreviewLooks
    @Environment(\.colorScheme) private var scheme

    private static let canvas = CGSize(width: 560, height: 250)

    /// Only the shown screen's row is picked in the miniature sidebar.
    nonisolated static func isHighlighted(_ route: AppRoute, screen: PreviewScreen) -> Bool { route == screen.route }

    private func isHighlighted(_ route: AppRoute) -> Bool { Self.isHighlighted(route, screen: screen) }

    var body: some View {
        SettingsPreviewCanvas(size: Self.canvas) {
            ZStack {
                PreviewPalette.backdrop
                window
                    .frame(width: 470, height: 206)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var window: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .background(PreviewPalette.window(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color.opacity(0.9)).frame(width: 7, height: 7)
                }
            }
            .padding(.bottom, 6)
            ForEach(AppRoute.serverViews, id: \.self) { route in
                HStack(spacing: 5) {
                    Image(systemName: route.symbol)
                        .font(.system(size: 8, weight: .semibold))
                        .frame(width: 10)
                    Text(L10n.t(route.labelKey))
                        .font(.system(size: 8.5, weight: isHighlighted(route) ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(isHighlighted(route) ? Color.primary : Color.secondary)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(
                    isHighlighted(route) ? PreviewPalette.faint(scheme) : .clear,
                    in: RoundedRectangle(cornerRadius: 4))
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 128)
        .frame(maxHeight: .infinity)
        .background(PreviewPalette.sidebar(scheme))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t(screen.route.labelKey))
                .font(.system(size: 11, weight: .bold))
                .contentTransition(.opacity)
            Group {
                switch screen {
                case .backups:
                    BackupsLayoutThumbnail(layout: looks.backupsLayout).id(looks.backupsLayout)
                case .plugins:
                    VStack(spacing: 0) {
                        PluginsHeaderThumbnail(layout: looks.pluginsHeader).frame(height: 62)
                        PluginsPagingThumbnail(paging: looks.pluginsPaging)
                    }
                    .id("\(looks.pluginsHeader)-\(looks.pluginsPaging)")
                case .files:
                    VStack(spacing: 6) {
                        HStack(spacing: 10) {
                            FileIconStyleThumbnail(style: looks.folderIcons, isDirectory: true)
                            FileIconStyleThumbnail(style: looks.fileIcons, isDirectory: false)
                        }
                        .frame(height: 42)
                        FilesViewModeThumbnail(mode: looks.filesViewMode)
                    }
                    .id("\(looks.filesViewMode)-\(looks.fileIcons)-\(looks.folderIcons)")
                }
            }
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
        .padding(12)
        .animation(Motion.standard, value: screen)
        .animation(Motion.standard, value: looks)
    }
}
