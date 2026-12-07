// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The "In the Field" header (PluginsHeaderLayout.field): one wide search
/// field on glass with the source at its left and a Filter button at its
/// right. The source opens a compact list of the sites (GlassChoiceList); Filter
/// opens the category and sort and shows how many differ from their defaults.
struct PluginsSearchBar: View {
    @Bindable var model: PluginsModel
    @State private var showsFilters = false
    @State private var showsSources = false

    private var filterCount: Int {
        PluginsHeaderLayout.activeFilterCount(category: model.category, sort: model.sort)
    }

    var body: some View {
        HStack(spacing: 8) {
            if model.support.sources.count > 1 {
                Button {
                    showsSources.toggle()
                } label: {
                    Label(L10n.t(model.source.titleKey), systemImage: "shippingbox")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .fixedSize()
                .accessibilityLabel(L10n.t("plugins.browser.platformLabel"))
                .popover(isPresented: $showsSources, arrowEdge: .bottom) { sources }
                Divider().frame(height: 18)
            }
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(
                L10n.t("plugins.browser.searchOn", ["platform": L10n.t(model.source.titleKey)]), text: $model.query
            )
            .textFieldStyle(.plain)
            .onSubmit { model.search() }
            .onChange(of: model.query) { model.search(debounce: true) }
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    model.search()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("native.settings.clearSearch"))
                .transition(.opacity)
            }
            Button {
                showsFilters.toggle()
            } label: {
                Label(filterTitle, systemImage: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(filterCount > 0 ? Color.accentColor : .secondary)
                    .contentTransition(.numericText(value: Double(filterCount)))
            }
            .buttonStyle(.borderless)
            .popover(isPresented: $showsFilters, arrowEdge: .bottom) { filters }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(Capsule())
        .frame(maxWidth: .infinity)
        .animation(Motion.snappy, value: model.query.isEmpty)
        .animation(Motion.snappy, value: filterCount)
    }

    private var filterTitle: String {
        let title = L10n.t("native.plugins.filter")
        return filterCount > 0 ? "\(title) (\(filterCount))" : title
    }

    /// The sites, in the list the console's level filter uses.
    private var sources: some View {
        GlassChoiceList(
            options: model.support.sources, selection: model.source, title: { L10n.t($0.titleKey) },
            pick: { picked in
                showsSources = false
                if let source = Self.switchTarget(picked, current: model.source) { model.changeSource(source) }
            })
    }

    /// The source to switch to, or nil when the current one is picked again.
    nonisolated static func switchTarget(_ picked: PluginSource, current: PluginSource) -> PluginSource? {
        picked == current ? nil : picked
    }

    private var filters: some View {
        Form {
            Picker(
                L10n.t("native.plugins.category"),
                selection: Binding(
                    get: { model.category },
                    set: {
                        model.category = $0
                        model.search()
                    })
            ) {
                Text(L10n.t("native.plugins.allCategories")).tag(String?.none)
                ForEach(model.categories, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
            }
            Picker(
                L10n.t("plugins.browser.sortLabel"),
                selection: Binding(
                    get: { model.sort },
                    set: {
                        model.sort = $0
                        model.search()
                    })
            ) {
                ForEach(PluginSort.allCases, id: \.self) { Text(L10n.t($0.titleKey)).tag($0) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 300)
    }
}
