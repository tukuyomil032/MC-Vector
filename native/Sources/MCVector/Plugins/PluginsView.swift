// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// Plugins / Mods (UI-010, React PluginBrowser): Browse searches the sources
/// the server type supports in a card grid with details in the inspector;
/// Installed manages the files in plugins/ or mods/, with search, updates,
/// Update All and Show in Finder.
struct PluginsView: View {
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(AppState.self) private var app
    @AppStorage(PluginsPaging.storageKey) private var paging: PluginsPaging = .infinite
    @AppStorage(PluginsHeaderLayout.storageKey) private var headerLayout = PluginsHeaderLayout.fallback
    @Bindable private var model: PluginsModel
    @State private var pendingUninstall: InstalledItem?
    @State private var pageField = ""

    #if DEBUG
        /// Capture states: open a tab or select the first result once loaded.
        struct CapturePreset {
            var tab: PluginsTab = .browse
            var selectFirst = false
            /// Installs the first result for real (confirming the preview) and
            /// then shows Installed.
            var installFirst = false
            /// Asks to install the first result and leaves the question open.
            var confirmFirst = false
        }

        static var capturePreset: CapturePreset?
    #endif

    /// The model comes from `AppState.plugins(for:)`, shared with the window toolbar.
    init(model: PluginsModel) {
        self.model = model
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
            if let bulk = model.bulk {
                BulkBar(progress: bulk) { Task { await model.cancelUpdateAll() } }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Divider()
            ZStack {
                switch model.tab {
                case .browse: browse.geometryGroup().transition(.opacity)
                case .installed: installedList.geometryGroup().transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // The two change places, search field included, behind the same blur as the sidebar's.
        .glassBlurPulse(model.tab, hold: 0.12, radius: 10)
        .animation(Motion.standard, value: model.tab)
        .animation(Motion.standard, value: model.bulk != nil)
        // The view and source switches are the system segmented control in the window toolbar
        // (PluginsToolbarSwitches), where macOS 26 draws it in Liquid Glass; the server toolbar
        // puts them before the server controls, with this view's model from AppState.
        .inspector(isPresented: inspectorShown) {
            Group {
                if let item = model.selected {
                    PluginInspector(model: model, item: item) {
                        Task { await install(item) }
                    } installVersion: { versionID in
                        Task { await model.install(item, versionID: versionID, feedback: feedback) }
                    }
                    .id(item.id)
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 520)
        }
        .task { await loadInitial() }
        .task(id: model.installedProjects) { await model.loadIcons(of: model.installedProjects) }
        .sheet(item: $model.pendingInstall) { pending in
            PluginInstallSheet(model: model, pending: pending)
        }
        .alert(item: $model.blocked) { blocked in
            if let url = blocked.externalURL {
                Alert(
                    title: Text(blocked.title), message: Text(blocked.message),
                    primaryButton: .default(Text(L10n.t("plugins.browser.open"))) { NSWorkspace.shared.open(url) },
                    secondaryButton: .cancel(Text(L10n.t("common.cancel"))))
            } else {
                Alert(title: Text(blocked.title), message: Text(blocked.message))
            }
        }
        .confirmationDialog(
            L10n.t("plugins.browser.uninstallTitle"),
            isPresented: Binding(get: { pendingUninstall != nil }, set: { if !$0 { pendingUninstall = nil } }),
            presenting: pendingUninstall
        ) { item in
            Button(L10n.t("plugins.browser.uninstall"), role: .destructive) {
                Task { await model.uninstall(item, feedback: feedback) }
            }
            Button(L10n.t("common.cancel"), role: .cancel) {}
        } message: { item in
            Text(L10n.t("plugins.browser.confirmUninstall", ["name": item.title]))
        }
        // Formatted numbers (compact downloads, counts, dates) in the view, inspector and sheets follow the app language.
        .environment(\.locale, Locale(identifier: L10n.language))
    }

    private var inspectorShown: Binding<Bool> {
        Binding(
            get: { model.tab == .browse && model.selection != nil },
            set: { if !$0 { model.selection = nil } })
    }

    private func loadInitial() async {
        model.search()
        await withDiscardingTaskGroup { group in
            group.addTask { await model.loadCategories() }
            group.addTask { await model.reloadInstalled(checkUpdates: true) }
        }
        #if DEBUG
            if let preset = Self.capturePreset {
                model.tab = preset.tab
                if preset.selectFirst {
                    for _ in 0..<100 where model.results.isEmpty {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    model.selection = model.results.first?.id
                }
                if preset.confirmFirst {
                    _ = await CaptureState.waitForCaptureCondition(attempts: 100) { !model.results.isEmpty }
                    if let first = model.results.first { await model.install(first, feedback: feedback) }
                }
                if preset.installFirst {
                    for _ in 0..<100 where model.results.isEmpty {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    if let first = model.results.first {
                        await model.install(first, feedback: feedback)
                        if let pending = model.pendingInstall {
                            model.pendingInstall = nil
                            await model.execute(pending, feedback: feedback)
                        } else {
                            CaptureState.note("[capture] install did not reach a confirmation")
                        }
                    }
                    model.tab = .installed
                    CaptureState.note("[capture] installed: \(model.installed.map(\.plugin.fileName))")
                }
            }
        #endif
    }

    private func install(_ item: PluginItem) async {
        if let installed = model.installedFile(for: item), installed.updateVersion != nil {
            await model.update(installed, feedback: feedback)
        } else {
            await model.install(item, feedback: feedback)
        }
    }

    // MARK: Header

    private var header: some View {
        @Bindable var model = model
        return VStack(spacing: 10) {
            // The result count goes first when the inspector narrows the row.
            ViewThatFits(in: .horizontal) {
                topRow(showsCount: true)
                topRow(showsCount: false)
            }
            HStack(spacing: 12) {
                switch (model.tab, headerLayout) {
                case (.browse, .rows): browseControls
                case (.browse, .field): PluginsSearchBar(model: model)
                case (.installed, _): installedControls
                }
            }
            .animation(Motion.standard, value: headerLayout)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func topRow(showsCount: Bool) -> some View {
        HStack(spacing: 12) {
            if showsCount { resultCount.fixedSize() }
            Spacer(minLength: 0)
        }
    }

    private func searchField(_ prompt: String, text: Binding<String>, onSubmit: @escaping () -> Void = {})
        -> some View
    {
        GlassSearchField(
            text: text, prompt: prompt, clearLabel: L10n.t("native.settings.clearSearch"), onSubmit: onSubmit
        )
        .frame(minWidth: 180, maxWidth: 360)
    }

    /// The source sits on the row it filters, before the search field (the
    /// "Sources Below" layout chosen in the UI Playground).
    @ViewBuilder private var browseControls: some View {
        @Bindable var model = model
        searchField(
            L10n.t("plugins.browser.searchOn", ["platform": L10n.t(model.source.titleKey)]),
            text: $model.query
        ) { model.search() }
        .onChange(of: model.query) { model.search(debounce: true) }

        GlassChoiceButton(
            symbol: "line.3.horizontal.decrease.circle", selection: categoryBinding,
            options: [String?.none] + model.categories.map { String?.some($0.id) },
            title: { id in
                id.flatMap { id in model.categories.first { $0.id == id }?.name }
                    ?? L10n.t("native.plugins.allCategories")
            }
        )
        .fixedSize()
        .accessibilityLabel(L10n.t("native.plugins.category"))

        GlassChoiceButton(
            symbol: "arrow.up.arrow.down", selection: sortBinding, options: PluginSort.allCases,
            title: { L10n.t($0.titleKey) }
        )
        .fixedSize()
        .help(L10n.t("plugins.browser.sortHint"))
        .accessibilityLabel(L10n.t("plugins.browser.sortLabel"))

        Spacer(minLength: 0)
    }

    @ViewBuilder private var resultCount: some View {
        if model.tab == .browse, let total = model.total, model.load == .loaded {
            Text(L10n.t("native.plugins.results", ["count": total.formatted()]))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(total)))
                .animation(Motion.value, value: total)
                .lineLimit(1)
        }
    }

    private var categoryBinding: Binding<String?> {
        Binding(
            get: { model.category },
            set: {
                model.category = $0
                model.search()
            })
    }

    private var sortBinding: Binding<PluginSort> {
        Binding(
            get: { model.sort },
            set: {
                model.sort = $0
                model.search()
            })
    }

    @ViewBuilder private var installedControls: some View {
        @Bindable var model = model
        searchField(L10n.t("native.plugins.searchInstalled"), text: $model.installedSearch)
        Spacer()
        if model.checkingUpdates {
            ProgressView().controlSize(.small)
            Text(L10n.t("plugins.browser.updateChecking")).foregroundStyle(.secondary)
        }
        Button(L10n.t("native.plugins.refresh"), systemImage: "arrow.clockwise") {
            Task { await model.reloadInstalled(checkUpdates: true) }
        }
        .labelStyle(.iconOnly)
        .glassButtonStyle()
        .disabled(model.checkingUpdates || model.bulk != nil)
        Button {
            Task { await model.updateAll(feedback: feedback) }
        } label: {
            Label(
                L10n.t("native.plugins.updateAll", ["count": model.updatable.count]),
                systemImage: "arrow.triangle.2.circlepath")
        }
        .glassButtonStyle(prominent: true)
        .disabled(model.updatable.isEmpty || model.bulk != nil)
    }

    // MARK: Browse

    @ViewBuilder private var browse: some View {
        switch model.load {
        case .idle, .loading:
            ScrollView { grid(placeholders: true) }.transition(.motionFade)
        case .failed(let error):
            ContentUnavailableView {
                Label(L10n.t("plugins.browser.searchError"), systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.uiText)
            } actions: {
                Button(L10n.t("plugins.browser.retry")) { model.search() }
                    .glassButtonStyle()
            }
            .transition(.motionFade)
        case .loaded where model.results.isEmpty:
            ContentUnavailableView(
                L10n.t("plugins.browser.noResults"), systemImage: "magnifyingglass",
                description: Text(L10n.t("plugins.browser.noResultsHint"))
            )
            .transition(.motionFade)
        case .loaded:
            ScrollView {
                grid(placeholders: false)
                footer
            }
            .transition(.motionFade)
        }
    }

    private func grid(placeholders: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 14)], spacing: 14) {
            if placeholders {
                ForEach(0..<9, id: \.self) { _ in PlaceholderCard() }
            } else {
                ForEach(model.results) { item in
                    PluginCard(
                        item: item, isSelected: model.selection == item.id,
                        progress: model.installing[item.id], installed: model.installedFile(for: item)
                    ) {
                        Task { await install(item) }
                    }
                    .onTapGesture {
                        withAnimation(Motion.standard) {
                            model.selection = model.selection == item.id ? nil : item.id
                        }
                    }
                    .onAppear {
                        if paging == .infinite, item.id == model.results.last?.id {
                            Task { await model.loadMore() }
                        }
                    }
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
        .padding(20)
    }

    @ViewBuilder private var footer: some View {
        switch paging {
        case .infinite:
            if model.isLoadingMore {
                ProgressView().padding(.bottom, 20)
            }
        case .pages:
            Pager(
                page: model.page, pageCount: model.pageCount, hasNext: !model.reachedEnd,
                field: $pageField
            ) { model.goTo(page: $0) }
            .padding(.bottom, 20)
        }
    }

}

// Installed tab, kept apart so the type body stays within the lint limit.
extension PluginsView {
    // MARK: Installed

    @ViewBuilder private var installedList: some View {
        switch model.installedLoad {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let error):
            ContentUnavailableView {
                Label(L10n.t("plugins.installed.title"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.uiText)
            } actions: {
                Button(L10n.t("plugins.browser.retry")) { Task { await model.reloadInstalled(checkUpdates: true) } }
                    .glassButtonStyle()
            }
        case .loaded where model.installed.isEmpty:
            ContentUnavailableView(
                L10n.t("plugins.installed.empty"), systemImage: "shippingbox",
                description: Text(
                    L10n.t("plugins.browser.installedEmptyHint", ["folder": model.support.targetDirectory])))
        case .loaded where model.visibleInstalled.isEmpty:
            ContentUnavailableView.search(text: model.installedSearch)
        case .loaded:
            List(model.visibleInstalled) { item in
                InstalledRow(
                    item: item, iconURL: item.plugin.origin.flatMap { model.iconURL(for: $0.project) },
                    isEnabled: model.isEnabled(item), progress: model.updating[item.plugin.fileName],
                    isBusy: model.bulk != nil,
                    toggle: { Task { await model.toggle(item, feedback: feedback) } },
                    update: { Task { await model.update(item, feedback: feedback) } }
                )
                .contextMenu { installedMenu(item) }
                // Otherwise the line under a row starts at its status, far on the right.
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
            .listStyle(.inset)
            .animation(Motion.standard, value: model.visibleInstalled)
        }
    }

    @ViewBuilder private func installedMenu(_ item: InstalledItem) -> some View {
        if item.updateVersion != nil {
            Button(L10n.t("plugins.browser.update"), systemImage: "arrow.triangle.2.circlepath") {
                Task { await model.update(item, feedback: feedback) }
            }
        }
        Button(
            L10n.t(item.plugin.enabled ? "plugins.browser.disable" : "plugins.browser.enable"),
            systemImage: item.plugin.enabled ? "pause.circle" : "play.circle"
        ) {
            Task { await model.toggle(item, feedback: feedback) }
        }
        .disabled(model.toggling[item.id] != nil)
        Button(L10n.t("native.serverSettings.showInFinder"), systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([model.fileURL(item)])
        }
        Divider()
        Button(L10n.t("plugins.browser.uninstall"), systemImage: "trash", role: .destructive) {
            pendingUninstall = item
        }
        .disabled(model.toggling[item.id] != nil)
    }
}

/// A grey card while the first page loads.
private struct PlaceholderCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().frame(width: 120, height: 10)
                    Capsule().frame(width: 70, height: 8)
                }
            }
            Capsule().frame(height: 8)
            Capsule().frame(width: 160, height: 8)
        }
        .foregroundStyle(.quaternary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .phaseAnimator([0.55, 1]) { content, phase in
            content.opacity(phase)
        } animation: { _ in
            .easeInOut(duration: 0.9)
        }
    }
}

/// Previous / next, the page number and a jump field (page mode).
struct Pager: View {
    let page: Int
    let pageCount: Int?
    let hasNext: Bool
    @Binding var field: String
    let go: (Int) -> Void

    var body: some View {
        // One piece of glass, like the toolbars' groups.
        HStack(spacing: 10) {
            Button(L10n.t("plugins.browser.prev"), systemImage: "chevron.left") { go(page - 1) }
                .disabled(page == 0)
            Text(pageLabel).rollingNumber(Double(page))
            Button(L10n.t("plugins.browser.next"), systemImage: "chevron.right") { go(page + 1) }
                .disabled(!hasNext)
            Divider().frame(height: 16)
            TextField(L10n.t("plugins.browser.pageNumberAriaLabel"), text: $field)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .frame(width: 44)
                .padding(.vertical, 3)
                .background(.quaternary.opacity(0.5), in: Capsule())
                .onSubmit(jump)
            Button(L10n.t("plugins.browser.go"), systemImage: "arrow.turn.down.right", action: jump)
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(Capsule())
    }

    private var pageLabel: String { Self.pageLabel(page: page, pageCount: pageCount) }

    private func jump() {
        guard let target = Self.jumpTarget(field, pageCount: pageCount) else { return }
        go(target)
        field = ""
    }

    /// "3 / 12", or "Page 3" while the total is unknown.
    nonisolated static func pageLabel(page: Int, pageCount: Int?) -> String {
        if let pageCount { return "\(page + 1) / \(pageCount)" }
        return L10n.t("plugins.browser.pageLabel", ["current": page + 1])
    }

    /// The 0-based page a typed number goes to, capped at the last page;
    /// nil for anything not a number from 1.
    nonisolated static func jumpTarget(_ field: String, pageCount: Int?) -> Int? {
        guard let number = Int(field.trimmingCharacters(in: .whitespaces)), number >= 1 else { return nil }
        return min(number, pageCount ?? number) - 1
    }
}

/// "Updating 2 of 5 — file.jar" with a bar and Cancel, during Update All.
private struct BulkBar: View {
    let progress: PluginBulkProgress
    let cancel: () -> Void

    var body: some View {
        let fraction = progress.total == 0 ? 0 : Double(progress.completed) / Double(progress.total)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(
                    L10n.t(
                        "native.plugins.updatingAll",
                        ["completed": progress.completed, "total": progress.total])
                )
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(progress.completed)))
                if !progress.currentFile.isEmpty {
                    Text(progress.currentFile).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button(L10n.t("common.cancel"), action: cancel).glassButtonStyle().controlSize(.small)
            }
            .font(.callout)
            ProgressView(value: fraction)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }
}
