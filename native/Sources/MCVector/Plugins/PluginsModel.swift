// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// A search result, identified across sources.
struct PluginItem: Identifiable, Hashable, Sendable {
    let record: PluginProjectRecord
    var id: String { "\(record.source)-\(record.id)" }
}

/// An installed file in plugins/ or mods/.
struct InstalledItem: Identifiable, Hashable, Sendable {
    let plugin: InstalledPlugin
    /// The file name without `.disabled`: turning a plugin on or off renames its file, and
    /// the list must see the same row, not one row leaving and another coming.
    let id: String

    init(plugin: InstalledPlugin) { self.init(plugin: plugin, id: Self.enabledName(plugin.fileName)) }

    private init(plugin: InstalledPlugin, id: String) {
        self.plugin = plugin
        self.id = id
    }

    /// A folder can hold both `x.jar` and `x.jar.disabled`; the disabled one then keeps its full name.
    static func items(_ plugins: [InstalledPlugin]) -> [InstalledItem] {
        let names = Set(plugins.map(\.fileName))
        return plugins.map { plugin in
            let item = InstalledItem(plugin: plugin)
            guard item.id != plugin.fileName, names.contains(item.id) else { return item }
            return InstalledItem(plugin: plugin, id: plugin.fileName)
        }
    }

    private static func enabledName(_ fileName: String) -> String {
        let suffix = ".disabled"
        return fileName.lowercased().hasSuffix(suffix) ? String(fileName.dropLast(suffix.count)) : fileName
    }

    /// This row with the update status `other` found, when both are the same version of the
    /// same project. The status comes from the network, the row from the folder.
    func withUpdate(of other: InstalledItem?) -> InstalledItem {
        guard let other, other.id == id, let origin = plugin.origin, origin == other.plugin.origin else { return self }
        var plugin = plugin
        plugin.update = other.plugin.update
        return InstalledItem(plugin: plugin, id: id)
    }

    /// The file name without `.jar` / `.jar.disabled`, for display and search.
    var title: String {
        var name = plugin.fileName
        for suffix in [".disabled", ".jar"] where name.lowercased().hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        return name
    }

    var updateVersion: String? {
        if case .available(let version) = plugin.update { return version }
        return nil
    }
}

enum PluginsTab: String, CaseIterable, Identifiable {
    case browse, installed
    var id: String { rawValue }
}

extension PluginSource {
    var titleKey: String {
        switch self {
        case .modrinth: "native.plugins.source.modrinth"
        case .hangar: "native.plugins.source.hangar"
        case .spiget: "native.plugins.source.spigot"
        }
    }
}

extension PluginSort {
    static let allCases: [PluginSort] = [.relevance, .downloads, .name, .compatibility]

    var titleKey: String {
        switch self {
        case .relevance: "plugins.browser.sortRelevance"
        case .downloads: "plugins.browser.sortDownloads"
        case .name: "plugins.browser.sortName"
        case .compatibility: "plugins.browser.sortCompatibility"
        }
    }
}

/// Plugins and mods of one server (UI-010, React PluginBrowser): search the
/// sources the server type supports, read details and the README, install
/// with the core's preview and policy, and manage installed files.
@MainActor
@Observable
final class PluginsModel {
    enum Load: Equatable {
        case idle
        case loading
        case loaded
        case failed(CoreError)
    }

    /// The install or update the user is asked to confirm.
    struct PendingInstall: Identifiable {
        let id = UUID()
        let title: String
        let preview: PluginInstallPreview
        /// The installed file this replaces (update), if any.
        let replacing: String?
    }

    /// A blocked install the user is told about (no token).
    struct Blocked: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let externalURL: URL?
    }

    static let pageSize: UInt32 = 24

    let server: ServerProfile
    let support: PluginServerSupport

    var tab: PluginsTab = .browse
    var source: PluginSource
    var query = ""
    var sort: PluginSort = .relevance
    var category: String?
    private(set) var categories: [PluginCategory] = []

    var results: [PluginItem] = []
    var total: UInt64?
    var load: Load = .idle
    var isLoadingMore = false
    var reachedEnd = false
    /// The page shown in page mode (0-based).
    private(set) var page = 0

    var selection: PluginItem.ID?
    private(set) var readme: Load = .idle
    private(set) var readmeHTML: String?
    private(set) var versions: [PluginVersionRecord] = []
    private(set) var versionsLoad: Load = .idle

    private(set) var installed: [InstalledItem] = []
    private(set) var installedLoad: Load = .idle
    private(set) var checkingUpdates = false
    /// Counts the update checks: only the newest one ends `checkingUpdates`.
    @ObservationIgnored private var checkNumber = 0
    /// Rows being turned on or off, with the state they go to.
    private(set) var toggling: [InstalledItem.ID: Bool] = [:]
    var installedSearch = ""

    /// Install progress by project item id (0...1, or nil while preparing).
    private(set) var installing: [PluginItem.ID: Double?] = [:]
    /// Update progress by installed file name.
    private(set) var updating: [String: Double?] = [:]
    private(set) var bulk: PluginBulkProgress?
    private var bulkOperation: PluginBulkOperation?

    var pendingInstall: PendingInstall?
    var blocked: Blocked?

    private var searchTask: Task<Void, Never>?
    private let searchPlugins: PluginSearch
    /// Counts the searches: a page asked for by an earlier one is dropped when it comes.
    @ObservationIgnored private var searchNumber = 0

    /// Icons of projects that are not among the results (dependencies, updates), once looked up.
    private(set) var icons: [PluginProject: String] = [:]
    private let projectRecord: ProjectLookup

    typealias PluginSearch = @Sendable (PluginSearchInput) async throws(CoreError) -> PluginSearchPage
    typealias ProjectLookup = @Sendable (PluginProject) async throws(CoreError) -> PluginProjectRecord

    init(
        server: ServerProfile, searchPlugins: @escaping PluginSearch = CoreClient.searchPlugins,
        projectRecord: @escaping ProjectLookup = CoreClient.pluginProjectRecord
    ) {
        self.server = server
        self.searchPlugins = searchPlugins
        self.projectRecord = projectRecord
        support = CoreClient.pluginSupport(software: server.software)
        source = support.sources.first ?? .modrinth
    }

    var selected: PluginItem? { results.first { $0.id == selection } }

    var visibleInstalled: [InstalledItem] {
        let needle = installedSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return installed }
        return installed.filter { $0.plugin.fileName.lowercased().contains(needle) }
    }

    var updatable: [InstalledItem] { installed.filter { $0.updateVersion != nil } }

    var pageCount: Int? {
        total.map { max(1, Int(($0 + UInt64(Self.pageSize) - 1) / UInt64(Self.pageSize))) }
    }

    /// The installed file that came from this project, if any.
    func installedFile(for item: PluginItem) -> InstalledItem? {
        installed.first { $0.plugin.origin?.project == item.record.project }
    }

    private var folderURL: URL {
        URL(fileURLWithPath: server.path, isDirectory: true)
            .appendingPathComponent(support.targetDirectory, isDirectory: true)
    }

    func fileURL(_ item: InstalledItem) -> URL { folderURL.appendingPathComponent(item.plugin.fileName) }

    // MARK: Search

    /// Starts a new search (debounced when typing).
    func search(debounce: Bool = false) {
        searchTask?.cancel()
        searchTask = Task {
            if debounce {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            await fetch(page: 0, append: false)
        }
    }

    func goTo(page: Int) {
        searchTask?.cancel()
        searchTask = Task { await fetch(page: max(0, page), append: false) }
    }

    func loadMore() async {
        guard load == .loaded, !isLoadingMore, !reachedEnd else { return }
        isLoadingMore = true
        let number = searchNumber
        await fetch(page: page + 1, append: true)
        // A new search has ended this one already, and can be loading more itself.
        if number == searchNumber { isLoadingMore = false }
    }

    private func fetch(page: Int, append: Bool) async {
        if !append {
            searchNumber += 1
            isLoadingMore = false
            withAnimation(Motion.standard) { load = .loading }
        }
        let number = searchNumber
        let input = PluginSearchInput(
            source: source, query: query.trimmingCharacters(in: .whitespaces),
            software: server.software, gameVersion: server.version,
            offset: UInt32(page) * Self.pageSize, limit: Self.pageSize, sort: sort, category: category)
        do {
            let result = try await searchPlugins(input)
            guard !Task.isCancelled, number == searchNumber else { return }
            let items = result.items.map(PluginItem.init)
            withAnimation(Motion.standard) {
                if append {
                    let known = Set(results.map(\.id))
                    results += items.filter { !known.contains($0.id) }
                } else {
                    results = items
                }
                total = result.total
                self.page = page
                reachedEnd =
                    items.count < Int(Self.pageSize)
                    || result.total.map { UInt64(results.count) >= $0 } ?? false
                load = .loaded
            }
        } catch {
            guard !Task.isCancelled, number == searchNumber else { return }
            if append {
                reachedEnd = true
            } else {
                withAnimation(Motion.standard) { load = .failed(error) }
            }
        }
    }

    func changeSource(_ source: PluginSource) {
        guard self.source != source else { return }
        self.source = source
        category = nil
        categories = []
        selection = nil
        search()
        Task { await loadCategories() }
    }

    func loadCategories() async {
        let source = source
        guard let list = try? await CoreClient.pluginCategories(source: source), source == self.source else {
            return
        }
        categories = list
    }

    // MARK: Detail

    func loadDetail() async {
        guard let item = selected else { return }
        readmeHTML = nil
        versions = []
        readme = .loading
        versionsLoad = .loading
        let project = item.record.project
        let software = server.software
        async let html = Self.capture { () async throws(CoreError) -> String? in
            try await CoreClient.pluginReadme(project: project)
        }
        async let list = Self.capture { () async throws(CoreError) -> [PluginVersionRecord] in
            try await CoreClient.pluginVersions(project: project, software: software)
        }
        let (readmeResult, versionsResult) = await (html, list)
        guard selection == item.id else { return }
        switch readmeResult {
        case .success(let text):
            readmeHTML = text
            readme = .loaded
        case .failure(let error): readme = .failed(error)
        }
        switch versionsResult {
        case .success(let list):
            versions = list
            versionsLoad = .loaded
        case .failure(let error): versionsLoad = .failed(error)
        }
    }

    nonisolated static func capture<T: Sendable>(
        _ body: @Sendable () async throws(CoreError) -> T
    ) async -> Result<T, CoreError> {
        do {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }

    // MARK: Install

    /// Installs `item`: the newest version that fits the server, or `versionID` picked in the
    /// detail's version list. A plugin already installed is replaced by the picked version.
    func install(_ item: PluginItem, versionID: String? = nil, feedback: FeedbackCenter) async {
        guard installing[item.id] == nil else { return }
        installing[item.id] = .some(nil)
        defer { installing[item.id] = nil }
        let replacing = versionID == nil ? nil : installedFile(for: item)?.plugin.fileName
        do {
            let preview = try await CoreClient.preparePluginInstall(
                serverID: server.id,
                project: item.record.project,
                versionID: versionID,
                replaceFileName: replacing)
            route(preview, title: item.record.name, replacing: replacing)
        } catch {
            report(error, title: item.record.name, feedback: feedback)
        }
    }

    /// The detail's versions, judged against this server's Minecraft version and software.
    var versionChoices: [PluginVersionChoice] {
        versions.map { PluginVersionChoice(record: $0, serverVersion: server.version, serverSoftware: server.software) }
    }

    func update(_ item: InstalledItem, feedback: FeedbackCenter) async {
        guard let project = item.plugin.origin?.project, updating[item.plugin.fileName] == nil else { return }
        updating[item.plugin.fileName] = .some(nil)
        defer { updating[item.plugin.fileName] = nil }
        do {
            let preview = try await CoreClient.preparePluginInstall(
                serverID: server.id,
                project: project,
                versionID: nil,
                replaceFileName: item.plugin.fileName)
            route(preview, title: item.title, replacing: item.plugin.fileName)
        } catch {
            report(error, title: item.title, feedback: feedback)
        }
    }

    /// Turns the core's policy into a confirmation or an explanation.
    func route(_ preview: PluginInstallPreview, title: String, replacing: String?) {
        switch preview.policy {
        case .confirm:
            if preview.token != nil {
                pendingInstall = PendingInstall(title: title, preview: preview, replacing: replacing)
            }
        case .externalDownload:
            blocked = Blocked(
                title: L10n.t("plugins.browser.externalDownload"),
                message: L10n.t("plugins.browser.downloadInstructions", ["folder": support.targetDirectory]),
                externalURL: preview.externalUrl.flatMap(URL.init(string:)))
        case .incompatible, .incompletePreview:
            blocked = Blocked(
                title: L10n.t("plugins.browser.incompatibleInstallTitle"),
                message: L10n.t(
                    "plugins.browser.incompatibleInstallDescription",
                    ["title": title, "software": server.software, "version": server.version]),
                externalURL: nil)
        case .unverifiedBlocked:
            blocked = Blocked(
                title: L10n.t("plugins.browser.unverifiedInstallTitle"),
                message: L10n.t("plugins.browser.unverifiedInstallDescription"), externalURL: nil)
        }
    }

    /// Runs a confirmed install or update with progress.
    func execute(_ pending: PendingInstall, feedback: FeedbackCenter) async {
        guard let token = pending.preview.token else { return }
        let itemID = results.first { $0.record.project == pending.preview.artifacts.first?.project }?.id
        let dependencies = pending.preview.artifacts.filter(\.dependency).map(\.id)
        let operation = CoreClient.executePluginInstall(token: token, confirmedDependencyIDs: dependencies)
        setProgress(itemID: itemID, replacing: pending.replacing, value: 0)
        let watcher = Task {
            for await event in operation.progress where event.total > 0 {
                setProgress(
                    itemID: itemID, replacing: pending.replacing,
                    value: Double(event.downloaded) / Double(event.total))
            }
        }
        defer {
            watcher.cancel()
            if let replacing = pending.replacing { updating[replacing] = nil }
            if let itemID { installing[itemID] = nil }
        }
        do {
            _ = try await operation.value()
            let key = pending.replacing == nil ? "plugins.browser.installSuccess" : "plugins.browser.updateSuccess"
            feedback.toast(.success, L10n.t(key, ["title": pending.title]))
            await reloadInstalled(checkUpdates: true)
        } catch {
            report(error, title: pending.title, feedback: feedback)
        }
    }

    private func setProgress(itemID: PluginItem.ID?, replacing: String?, value: Double) {
        withAnimation(Motion.value) {
            if let replacing { updating[replacing] = value }
            if let itemID { installing[itemID] = value }
        }
    }

    func report(_ error: CoreError, title: String, feedback: FeedbackCenter) {
        let keys: (String, String) =
            switch error.pluginInstallFailure {
            case .incompatible: ("incompatibleInstallTitle", "incompatibleInstallDescription")
            case .checksum: ("checksumInstallTitle", "checksumInstallDescription")
            case .unverified: ("unverifiedInstallTitle", "unverifiedInstallDescription")
            case .size: ("sizeInstallTitle", "sizeInstallDescription")
            case .destination: ("destinationInstallTitle", "destinationInstallDescription")
            case .source: ("sourceInstallTitle", "sourceInstallDescription")
            case nil: ("", "")
            }
        if keys.0.isEmpty {
            feedback.showError(L10n.t("plugins.browser.unknownInstallError"), message: error.uiText)
        } else {
            feedback.showError(
                L10n.t("plugins.browser.\(keys.0)"),
                message: L10n.t(
                    "plugins.browser.\(keys.1)",
                    ["title": title, "software": server.software, "version": server.version]))
        }
    }

}

// Icons and the installed tab, kept apart so the type body stays within the lint limit.
extension PluginsModel {
    // MARK: Icons

    /// The project's icon, if a search result or a lookup has given one.
    func iconURL(for project: PluginProject) -> String? {
        results.first { $0.record.project == project }?.record.iconUrl ?? icons[project]
    }

    /// Looks up the icons the results do not have. The install sheet shows letters until
    /// they come, and keeps them when a lookup fails.
    func loadIcons(for artifacts: [PluginArtifactPreview]) async {
        await loadIcons(of: artifacts.map(\.project))
    }

    /// The projects the installed files came from; a jar put there by hand has none.
    var installedProjects: [PluginProject] { installed.compactMap(\.plugin.origin?.project) }

    func loadIcons(of projects: [PluginProject]) async {
        let missing = Set(projects).filter { iconURL(for: $0) == nil }
        let lookup = projectRecord
        await withTaskGroup(of: (PluginProject, String?).self) { group in
            for project in missing {
                group.addTask { (project, try? await lookup(project).iconUrl) }
            }
            for await (project, icon) in group {
                if let icon { icons[project] = icon }
            }
        }
    }

    // MARK: Installed

    func reloadInstalled(checkUpdates: Bool) async {
        if installedLoad != .loaded { installedLoad = .loading }
        do {
            let list = try await CoreClient.installedPlugins(serverID: server.id)
            withAnimation(Motion.standard) {
                // The folder says nothing about updates: what the last check found still holds.
                installed = Self.adding(updatesOf: installed, to: InstalledItem.items(list))
                installedLoad = .loaded
            }
        } catch {
            installedLoad = .failed(error)
            return
        }
        guard checkUpdates else { return }
        checkNumber += 1
        let number = checkNumber
        checkingUpdates = true
        defer { if number == checkNumber { checkingUpdates = false } }
        if let list = try? await CoreClient.installedPlugins(serverID: server.id, checkUpdates: true) {
            // Files can be switched, updated or removed while the check runs: only the
            // statuses are taken from it, not its list.
            withAnimation(Motion.standard) {
                installed = Self.adding(updatesOf: InstalledItem.items(list), to: installed)
            }
        }
    }

    nonisolated static func adding(updatesOf known: [InstalledItem], to items: [InstalledItem]) -> [InstalledItem] {
        let known = Dictionary(uniqueKeysWithValues: known.map { ($0.id, $0) })
        return items.map { $0.withUpdate(of: known[$0.id]) }
    }

    /// What the row's switch shows: at once where it goes, and back when that failed.
    func isEnabled(_ item: InstalledItem) -> Bool { toggling[item.id] ?? item.plugin.enabled }

    func toggle(_ item: InstalledItem, feedback: FeedbackCenter) async {
        // The file is being renamed: a second press would ask for the old name.
        guard toggling[item.id] == nil else { return }
        withAnimation(Motion.snappy) { toggling[item.id] = !item.plugin.enabled }
        defer { withAnimation(Motion.snappy) { toggling[item.id] = nil } }
        do {
            _ = try await CoreClient.toggleInstalledPlugin(serverID: server.id, fileName: item.plugin.fileName)
            let key = item.plugin.enabled ? "plugins.browser.pluginDisabled" : "plugins.browser.pluginEnabled"
            feedback.toast(.success, L10n.t(key, ["title": item.title]))
        } catch {
            feedback.showError(L10n.t("plugins.browser.toggleErrorTitle"), message: error.uiText)
        }
        await reloadInstalled(checkUpdates: false)
    }

    func uninstall(_ item: InstalledItem, feedback: FeedbackCenter) async {
        do {
            try await CoreClient.uninstallPlugin(serverID: server.id, fileName: item.plugin.fileName)
            feedback.toast(.success, L10n.t("plugins.browser.uninstallSuccess", ["title": item.title]))
        } catch {
            feedback.showError(L10n.t("plugins.browser.uninstallErrorTitle"), message: error.uiText)
        }
        await reloadInstalled(checkUpdates: false)
    }

    /// Updates every file with an update, one after another, through the core.
    func updateAll(feedback: FeedbackCenter) async {
        guard bulkOperation == nil else { return }
        let operation = CoreClient.bulkUpdatePlugins(serverID: server.id)
        bulkOperation = operation
        withAnimation(Motion.standard) {
            bulk = PluginBulkProgress(
                operationId: operation.operationID, completed: 0, total: UInt32(updatable.count), currentFile: "")
        }
        let watcher = Task {
            for await event in operation.progress {
                withAnimation(Motion.value) { bulk = event }
            }
        }
        defer {
            watcher.cancel()
            bulkOperation = nil
            withAnimation(Motion.standard) { bulk = nil }
        }
        do {
            let outcome = try await operation.value()
            let updated = outcome.items.filter { if case .updated = $0.status { true } else { false } }.count
            let failed = outcome.items.filter { if case .failed = $0.status { true } else { false } }.count
            feedback.toast(
                failed == 0 ? .success : .warning,
                L10n.t("native.plugins.bulkDone", ["updated": updated, "failed": failed]))
        } catch {
            feedback.showError(L10n.t("native.plugins.bulkFailed"), message: error.uiText)
        }
        await reloadInstalled(checkUpdates: true)
    }

    func cancelUpdateAll() async {
        await bulkOperation?.cancel()
    }
}
