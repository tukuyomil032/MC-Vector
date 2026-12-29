// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// PluginsModel: item values, paths, paging, and the install decisions. Search,
/// the detail pane and install preparation reach the catalogs, so they are not
/// called here: the install decisions are tested through `route` and `report`.
/// The installed tab, which runs on a copy of a fixture server, is in
/// PluginsModelInstalledTests.
@Suite("PluginsModel")
@MainActor
struct PluginsModelTests {
    private func preview(
        token: String? = "token", policy: PluginInstallPolicy, externalURL: String? = nil
    ) -> PluginInstallPreview {
        PluginInstallPreview(
            token: token, expiresInSeconds: 300, serverId: "s", serverVersion: "1.21.10",
            serverSoftware: "Paper", targetDirectory: "plugins", artifacts: [], missingDependencyIds: [],
            externalUrl: externalURL, requiresUnverifiedDownloads: false, policy: policy)
    }

    private func project(_ id: String = "abc", source: PluginSource = .modrinth) -> PluginProjectRecord {
        PluginProjectRecord(
            id: id, slug: id, name: "Name \(id)", author: "author", summary: "summary", iconUrl: nil, downloads: 1,
            compatibility: .compatible, projectUrl: "https://example.test/\(id)", source: source,
            project: .modrinth(projectId: id), supportedVersions: ["1.21.10"])
    }

    private func item(
        _ fileName: String, enabled: Bool = true, origin: PluginOrigin? = nil, update: PluginUpdateStatus = .local
    ) -> InstalledItem {
        InstalledItem(plugin: InstalledPlugin(fileName: fileName, enabled: enabled, origin: origin, update: update))
    }

    private func paper() -> PluginsModel {
        PluginsModel(server: Fixtures.server("plugins-test", software: "Paper"))
    }

    // MARK: Items

    @Test(arguments: [
        ("Essentials.jar", "Essentials"),
        ("Essentials.jar.disabled", "Essentials"),
        ("Essentials.DISABLED", "Essentials"),
        ("a.disabled.jar", "a.disabled"),
        ("notes.txt", "notes.txt"),
    ])
    func aTitleDropsTheJarAndDisabledSuffixes(fileName: String, title: String) {
        #expect(item(fileName).title == title)
    }

    @Test func onlyAnAvailableUpdateShowsAVersion() {
        #expect(item("a.jar", update: .available(version: "2.0")).updateVersion == "2.0")
        #expect(item("a.jar", update: .upToDate).updateVersion == nil)
        #expect(item("a.jar", update: .local).updateVersion == nil)
        #expect(item("a.jar", update: .unknown).updateVersion == nil)
    }

    @Test func aResultIsIdentifiedBySourceAndProject() {
        #expect(PluginItem(record: project("abc")).id == "modrinth-abc")
        #expect(PluginItem(record: project("7", source: .spiget)).id == "spiget-7")
    }

    @Test func theSourceAndSortChoicesAreTranslated() {
        for source in [PluginSource.modrinth, .hangar, .spiget] {
            #expect(StringCatalog.entries[source.titleKey] != nil, "\(source.titleKey)")
        }
        #expect(PluginSort.allCases == [.relevance, .downloads, .name, .compatibility])
        for sort in PluginSort.allCases {
            #expect(StringCatalog.entries[sort.titleKey] != nil, "\(sort.titleKey)")
        }
        #expect(Set(PluginSort.allCases.map(\.titleKey)).count == PluginSort.allCases.count)
    }

    @Test func theTabsAreBrowseThenInstalled() {
        #expect(PluginsTab.allCases.map(\.rawValue) == ["browse", "installed"])
    }

    // MARK: Start and paths

    @Test func theServerTypeDecidesTheSourcesAndTheFolder() {
        let paper = PluginsModel(server: Fixtures.server("paper", software: "Paper"))
        #expect(paper.support.sources == [.modrinth, .hangar, .spiget])
        #expect(paper.support.targetDirectory == "plugins")
        #expect(paper.source == .modrinth)

        let fabric = PluginsModel(server: Fixtures.server("fabric", software: "Fabric"))
        #expect(fabric.support.sources == [.modrinth])
        #expect(fabric.support.targetDirectory == "mods")

        let vanilla = PluginsModel(server: Fixtures.server("vanilla", software: "Vanilla"))
        #expect(vanilla.support.sources == [.modrinth, .spiget])
        #expect(vanilla.tab == .browse)
        #expect(vanilla.query.isEmpty)
        #expect(vanilla.sort == .relevance)
    }

    @Test func aFileIsFoundInTheTargetFolderOfTheServer() {
        let fabric = PluginsModel(server: Fixtures.server("mods-server", software: "Fabric"))
        #expect(fabric.fileURL(item("sodium.jar")).path == "/servers/mods-server/mods/sodium.jar")

        let model = PluginsModel(server: Fixtures.server("plugins-server", software: "Paper"))
        #expect(
            model.fileURL(item("Essentials.jar.disabled")).path
                == "/servers/plugins-server/plugins/Essentials.jar.disabled")
    }

    // MARK: Results and paging

    @Test func theSelectedResultIsTheOneWithTheSelectedID() {
        let model = paper()
        let first = PluginItem(record: project("one"))
        let second = PluginItem(record: project("two"))
        model.results = [first, second]
        #expect(model.selected == nil)
        model.selection = second.id
        #expect(model.selected == second)
        model.selection = "missing"
        #expect(model.selected == nil)
    }

    @Test func thePageCountRoundsUpAndNeedsAKnownTotal() {
        let model = paper()
        #expect(PluginsModel.pageSize == 24)
        #expect(model.pageCount == nil)
        for (total, pages) in [(0, 1), (1, 1), (24, 1), (25, 2), (48, 2), (49, 3)] {
            model.total = UInt64(total)
            #expect(model.pageCount == pages, "\(total) results")
        }
    }

    @Test func loadMoreWaitsForALoadedPageThatIsNotTheLast() async {
        let model = paper()
        // Nothing is loaded yet.
        await model.loadMore()
        #expect(model.results.isEmpty)
        #expect(model.page == 0)

        // The last page is loaded: there is nothing more to read.
        model.load = .loaded
        model.reachedEnd = true
        await model.loadMore()
        #expect(model.page == 0)
        #expect(!model.isLoadingMore)

        // A page is already being read.
        model.reachedEnd = false
        model.isLoadingMore = true
        await model.loadMore()
        #expect(model.isLoadingMore)
        #expect(model.page == 0)
    }

    /// Answers a search only when the test says so, in any order.
    private actor Catalog {
        private var waiting: [String: CheckedContinuation<Result<PluginSearchPage, CoreError>, Never>] = [:]

        func search(_ input: PluginSearchInput) async throws(CoreError) -> PluginSearchPage {
            let result = await withCheckedContinuation { waiting["\(input.query) \(input.offset)"] = $0 }
            return try result.get()
        }

        /// Waits for the search for `key` ("query offset") and ends it.
        func answer(_ key: String, _ result: Result<PluginSearchPage, CoreError>) async {
            while waiting[key] == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
            waiting.removeValue(forKey: key)?.resume(returning: result)
        }
    }

    /// Sleeps between looks: a loop of yields can keep a slow machine from running the work it
    /// waits for. Ends with the test's time limit.
    private func wait(until condition: () -> Bool) async {
        while !condition(), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private func page(_ prefix: String, count: Int = Int(PluginsModel.pageSize)) -> PluginSearchPage {
        PluginSearchPage(items: (0..<count).map { project("\(prefix)\($0)") }, total: 100)
    }

    /// Scrolls for more of "old", then searches for "new", whose first page arrives first.
    private func searchAgainWhileLoadingMore(
        then late: Result<PluginSearchPage, CoreError>
    ) async -> (model: PluginsModel, catalog: Catalog) {
        let catalog = Catalog()
        let model = PluginsModel(server: Fixtures.server("plugins-test", software: "Paper")) {
            input throws(CoreError) in try await catalog.search(input)
        }
        model.query = "old"
        model.search()
        await catalog.answer("old 0", .success(page("old")))
        await wait { model.load == .loaded }

        let more = Task { await model.loadMore() }
        await wait { model.isLoadingMore }
        model.query = "new"
        model.search()
        await catalog.answer("new 0", .success(page("new")))
        await wait { model.results.first?.record.id == "new0" }
        // The next page of the new search does not wait for the old one.
        #expect(!model.isLoadingMore)
        await catalog.answer("old 24", late)
        await more.value
        return (model, catalog)
    }

    @Test(.timeLimit(.minutes(1))) func aLatePageOfTheLastSearchIsNotAdded() async throws {
        let (model, catalog) = await searchAgainWhileLoadingMore(then: .success(page("late")))
        #expect(model.results.count == 24)
        #expect(model.results.allSatisfy { $0.record.id.hasPrefix("new") })
        // With another page the search below would ask for a page that no one answers.
        try #require(model.page == 0)

        let more = Task { await model.loadMore() }
        await catalog.answer("new 24", .success(page("more")))
        await more.value
        #expect(model.results.count == 48)
        #expect(model.page == 1)
        #expect(!model.isLoadingMore)
    }

    @Test(.timeLimit(.minutes(1))) func aLateFailureOfTheLastSearchDoesNotEndTheNewOne() async {
        let failure = CoreError(code: "plugins.network", message: "offline", retryable: true)
        let (model, _) = await searchAgainWhileLoadingMore(then: .failure(failure))
        #expect(!model.reachedEnd)
        #expect(model.load == .loaded)
    }

    @Test func choosingTheSourceThatIsAlreadyShownChangesNothing() {
        let model = paper()
        model.selection = "modrinth-abc"
        model.category = "adventure"
        model.changeSource(model.source)
        #expect(model.selection == "modrinth-abc")
        #expect(model.category == "adventure")
    }

    @Test func withNothingSelectedTheDetailsAreNotLoaded() async {
        let model = paper()
        await model.loadDetail()
        #expect(model.readme == .idle)
        #expect(model.versionsLoad == .idle)
        #expect(model.readmeHTML == nil)
        #expect(model.versions.isEmpty)
    }

    /// The first capture of a result is the value; a thrown CoreError is the failure.
    @Test func captureKeepsTheValueOrTheError() async {
        let value = await PluginsModel.capture { () async throws(CoreError) -> Int in 7 }
        #expect(value.successValue == 7)

        let failure = await PluginsModel.capture { () async throws(CoreError) -> Int in
            throw CoreError(code: "plugin.io", message: "m", retryable: false)
        }
        #expect(failure.failureValue?.code == "plugin.io")
    }

    // MARK: Install decisions

    @Test func aConfirmableInstallWaitsForTheUser() {
        let model = paper()
        model.route(
            preview(policy: .confirm(unknownCompatibility: false, unverifiedDownloads: false)),
            title: "Essentials", replacing: nil)
        #expect(model.pendingInstall?.title == "Essentials")
        #expect(model.pendingInstall?.replacing == nil)
        #expect(model.pendingInstall?.preview.token == "token")
        #expect(model.blocked == nil)
    }

    @Test func anUpdateRemembersTheFileItReplaces() {
        let model = paper()
        model.route(
            preview(policy: .confirm(unknownCompatibility: false, unverifiedDownloads: false)),
            title: "Essentials", replacing: "Essentials.jar")
        #expect(model.pendingInstall?.replacing == "Essentials.jar")
    }

    @Test func aConfirmationWithoutATokenIsIgnored() {
        let model = paper()
        model.route(
            preview(token: nil, policy: .confirm(unknownCompatibility: false, unverifiedDownloads: false)),
            title: "Essentials", replacing: nil)
        #expect(model.pendingInstall == nil)
        #expect(model.blocked == nil)
    }

    @Test func anExternalDownloadPointsAtTheProjectPage() {
        let model = paper()
        model.route(
            preview(policy: .externalDownload, externalURL: "https://example.test/essentials"),
            title: "Essentials", replacing: nil)
        #expect(model.pendingInstall == nil)
        #expect(model.blocked?.title == L10n.t("plugins.browser.externalDownload"))
        #expect(model.blocked?.message == L10n.t("plugins.browser.downloadInstructions", ["folder": "plugins"]))
        #expect(model.blocked?.externalURL == URL(string: "https://example.test/essentials"))
    }

    @Test func anExternalDownloadWithoutAPageHasNoLink() {
        let model = paper()
        model.route(preview(policy: .externalDownload), title: "Essentials", replacing: nil)
        #expect(model.blocked != nil)
        #expect(model.blocked?.externalURL == nil)
    }

    @Test func aPluginThatIsNotCompatibleExplainsTheServer() {
        for policy in [PluginInstallPolicy.incompatible, .incompletePreview] {
            let model = paper()
            model.route(preview(policy: policy), title: "Essentials", replacing: nil)
            #expect(model.blocked?.title == L10n.t("plugins.browser.incompatibleInstallTitle"))
            #expect(
                model.blocked?.message
                    == L10n.t(
                        "plugins.browser.incompatibleInstallDescription",
                        ["title": "Essentials", "software": "Paper", "version": "1.21.10"]))
            #expect(model.blocked?.externalURL == nil)
            #expect(model.pendingInstall == nil)
        }
    }

    @Test func anUnverifiedPluginExplainsWhyItIsBlocked() {
        let model = paper()
        model.route(preview(policy: .unverifiedBlocked), title: "Essentials", replacing: nil)
        #expect(model.blocked?.title == L10n.t("plugins.browser.unverifiedInstallTitle"))
        #expect(model.blocked?.message == L10n.t("plugins.browser.unverifiedInstallDescription"))
    }

    @Test(arguments: [
        ("plugin.incompatible", "incompatibleInstallTitle", "incompatibleInstallDescription"),
        ("download.checksum_mismatch", "checksumInstallTitle", "checksumInstallDescription"),
        ("plugin.unverified_blocked", "unverifiedInstallTitle", "unverifiedInstallDescription"),
        ("download.too_large", "sizeInstallTitle", "sizeInstallDescription"),
        ("plugin.destination_rejected", "destinationInstallTitle", "destinationInstallDescription"),
        ("plugin.source_rejected", "sourceInstallTitle", "sourceInstallDescription"),
    ])
    func eachInstallFailureExplainsItselfWithTheProject(code: String, titleKey: String, descriptionKey: String) async {
        let model = paper()
        let feedback = FeedbackCenter()
        model.report(CoreError(code: code, message: "raw", retryable: false), title: "Essentials", feedback: feedback)
        let request = await FeedbackDriver.error(feedback)
        #expect(request?.title == L10n.t("plugins.browser.\(titleKey)"))
        #expect(
            request?.message
                == L10n.t(
                    "plugins.browser.\(descriptionKey)",
                    ["title": "Essentials", "software": "Paper", "version": "1.21.10"]))
    }

    @Test func anUnrecognizedInstallFailureShowsTheCoreMessage() async {
        let model = paper()
        let feedback = FeedbackCenter()
        let error = CoreError(code: "plugin.catalog_failed", message: "The catalog is down", retryable: true)
        model.report(error, title: "Essentials", feedback: feedback)
        let request = await FeedbackDriver.error(feedback)
        #expect(request?.title == L10n.t("plugins.browser.unknownInstallError"))
        #expect(request?.message == error.uiText)
    }

    // MARK: Installing and updating (no catalog needed)

    @Test func installingWithoutATokenDoesNothing() async {
        let model = paper()
        let feedback = FeedbackCenter()
        let pending = PluginsModel.PendingInstall(
            title: "Essentials", preview: preview(token: nil, policy: .externalDownload), replacing: nil)
        await model.execute(pending, feedback: feedback)
        #expect(feedback.modal == nil)
        #expect(feedback.toast == nil)
        #expect(model.installing.isEmpty)
    }

    @Test func aTokenTheCoreNeverIssuedReportsAnInstallErrorAndClearsItsProgress() async throws {
        _ = try TestCore.dataDirectory()
        let model = PluginsModel(server: Fixtures.server(TestCore.serverID, software: "Paper"))
        let feedback = FeedbackCenter()
        let pending = PluginsModel.PendingInstall(
            title: "Essentials",
            preview: preview(
                token: "never-issued", policy: .confirm(unknownCompatibility: false, unverifiedDownloads: false)),
            replacing: "Essentials.jar")
        await model.execute(pending, feedback: feedback)
        let request = await FeedbackDriver.error(feedback)
        #expect(request?.title == L10n.t("plugins.browser.unknownInstallError"))
        #expect(model.installing.isEmpty)
        #expect(model.updating.isEmpty)
    }

    @Test func aLocalFileHasNothingToUpdateFrom() async {
        let model = paper()
        let feedback = FeedbackCenter()
        await model.update(item("Essentials.jar"), feedback: feedback)
        #expect(model.updating.isEmpty)
        #expect(feedback.modal == nil)
        #expect(feedback.toast == nil)
    }
}

extension Result {
    fileprivate var successValue: Success? {
        if case .success(let value) = self { return value }
        return nil
    }

    fileprivate var failureValue: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
