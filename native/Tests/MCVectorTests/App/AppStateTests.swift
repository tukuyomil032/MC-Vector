// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("AppState")
@MainActor
struct AppStateTests {
    private func state(selected: String? = "a") -> AppState {
        let app = AppState()
        app.setServersForPreview([Fixtures.server("a"), Fixtures.server("b")], selected: selected)
        return app
    }

    // MARK: Servers

    @Test func startsLoadingWithNothingSelected() {
        let app = AppState()
        #expect(app.serversLoad == .loading)
        #expect(app.servers.isEmpty)
        #expect(app.selectedServer == nil)
        #expect(app.route == .dashboard)
    }

    @Test func onlyAnEmptyListThatWasReadMeansNoServers() {
        let app = AppState()
        #expect(app.mayHaveServers, "not read yet")
        app.setServersForPreview([], selected: nil)
        #expect(!app.mayHaveServers)
        app.setServersForPreview([Fixtures.server("a")], selected: "a")
        #expect(app.mayHaveServers)
    }

    @Test func selectedServerFollowsTheID() {
        let app = state()
        #expect(app.selectedServer?.id == "a")
        app.selectServer("b")
        #expect(app.selectedServer?.id == "b")
        app.selectedServerID = "gone"
        #expect(app.selectedServer == nil)
    }

    @Test func reloadServersReadsTheCoreAndSelectsTheFirst() async throws {
        _ = try TestCore.dataDirectory()
        let app = AppState()
        await app.reloadServers()
        #expect(app.serversLoad == .loaded)
        #expect(app.servers.contains { $0.id == TestCore.serverID })
        #expect(app.selectedServerID == app.servers.first?.id)
    }

    @Test func reloadServersKeepsAnExistingSelection() async throws {
        _ = try TestCore.dataDirectory()
        let app = AppState()
        app.selectedServerID = TestCore.secondServerID
        await app.reloadServers()
        #expect(app.selectedServerID == TestCore.secondServerID)
    }

    @Test func reloadServersCanLeaveTheSelectionEmpty() async throws {
        _ = try TestCore.dataDirectory()
        let app = AppState()
        await app.reloadServers(selectFirstIfMissing: false)
        #expect(app.selectedServerID == nil)
    }

    @Test func filesHostsAreOnePerServer() {
        let app = state()
        #expect(app.files(for: "a") === app.files(for: "a"))
        #expect(app.files(for: "a") !== app.files(for: "b"))
        #expect(app.files(for: "b").serverID == "b")
    }

    // MARK: Navigation

    @Test func navigatingRemembersThePreviousView() {
        let app = state()
        app.navigate(to: .files)
        #expect(app.route == .files)
        #expect(app.previousRoute == .dashboard)
        app.navigate(to: .files)
        #expect(app.previousRoute == .dashboard)
    }

    @Test func propertiesAndGeneralSettingsOpenTheSettingsWindow() {
        let app = state()
        app.navigate(to: .properties)
        #expect(app.route == .dashboard)
        #expect(app.settingsRequest?.page == .properties(.game))
        #expect(app.settingsRequest?.serverID == "a")
        app.navigate(to: .generalSettings)
        #expect(app.route == .dashboard)
        #expect(app.settingsRequest?.page == SettingsSection.server.firstPage)
    }

    @Test func returningGoesToThePreviousViewOrTheDashboard() {
        let app = state()
        app.returnToPreviousView()
        #expect(app.route == .dashboard)
        app.navigate(to: .console)
        app.navigate(to: .users)
        app.returnToPreviousView()
        #expect(app.route == .console)
        #expect(app.previousRoute == .users)
    }

    @Test(arguments: [true, false])
    func cyclingWalksTheServerViewsAndWraps(forward: Bool) {
        let app = state()
        var seen: [AppRoute] = []
        for _ in AppRoute.serverViews {
            app.cycleServerView(forward: forward)
            seen.append(app.route)
        }
        #expect(seen.last == .dashboard)
        #expect(Set(seen) == Set(AppRoute.serverViews))
        let expectedFirst: AppRoute = forward ? .console : .backups
        #expect(seen.first == expectedFirst)
    }

    @Test func cyclingFromAViewOutsideTheListStartsFromTheDashboard() {
        let app = state()
        app.navigate(to: .proxy)
        app.cycleServerView(forward: true)
        #expect(app.route == .console)
    }

    // MARK: Unsaved editor

    @Test func anUnsavedEditorHoldsNavigationUntilAnswered() {
        let app = state()
        app.hasUnsavedEditor = true
        app.navigate(to: .console)
        #expect(app.route == .dashboard)
        #expect(app.pendingLeave == .route(.console))
        app.performLeave(.route(.console))
        #expect(app.route == .console)
        #expect(!app.hasUnsavedEditor)
        #expect(app.pendingLeave == nil)
    }

    @Test func anUnsavedEditorHoldsServerSwitches() {
        let app = state()
        app.hasUnsavedEditor = true
        app.selectServer("b")
        #expect(app.selectedServerID == "a")
        #expect(app.pendingLeave == .server("b"))
        app.performLeave(.server("b"))
        #expect(app.selectedServerID == "b")
    }

    @Test func anUnsavedEditorHoldsReturningToThePreviousView() {
        let app = state()
        app.navigate(to: .files)
        app.hasUnsavedEditor = true
        app.returnToPreviousView()
        #expect(app.route == .files)
        #expect(app.pendingLeave == .previousView)
        app.performLeave(.previousView)
        #expect(app.route == .dashboard)
    }

    @Test func savingHoldsNavigationWithoutAsking() {
        let app = state()
        app.isEditorSaving = true
        app.navigate(to: .console)
        #expect(app.route == .dashboard)
        #expect(app.pendingLeave == nil)
    }

    @Test func closingTheEditorOnlyClearsTheFlags() {
        let app = state()
        app.hasUnsavedEditor = true
        app.pendingLeave = .closeEditor
        app.performLeave(.closeEditor)
        #expect(!app.hasUnsavedEditor)
        #expect(app.pendingLeave == nil)
        #expect(app.route == .dashboard)
    }

    @Test func closingTheWindowWaitsForTheUnsavedEditor() {
        let app = state()
        var closed = 0
        app.closeWindow = { closed += 1 }
        #expect(app.mayCloseWindow())
        app.hasUnsavedEditor = true
        #expect(!app.mayCloseWindow())
        #expect(app.pendingLeave == .closeWindow)
        app.performLeave(.closeWindow)
        #expect(closed == 1)
        #expect(app.mayCloseWindow())
    }

    @Test func selectingTheSameServerAsksNothing() {
        let app = state()
        app.hasUnsavedEditor = true
        app.selectServer("a")
        #expect(app.pendingLeave == nil)
    }

    // MARK: Settings and sheets

    @Test func openSettingsDefaultsToTheAboutPage() {
        let app = state()
        app.openSettings()
        #expect(app.settingsRequest?.page == .app(.about))
        #expect(app.settingsRequest?.serverID == "a")
    }

    @Test func openServerSettingsUsesTheServerGiven() {
        let app = state()
        app.openServerSettings(serverID: "b")
        #expect(app.settingsRequest?.serverID == "b")
        #expect(app.settingsRequest?.page.section == .server)
    }

    @Test func eachSettingsRequestIsNew() {
        let app = state()
        app.openSettings()
        let first = app.settingsRequest?.id
        app.openSettings()
        #expect(app.settingsRequest?.id != first)
    }

    @Test func backupsRevisionCountsPerServer() {
        let app = state()
        app.backupsChanged("a")
        app.backupsChanged("a")
        app.backupsChanged("b")
        #expect(app.backupsRevision == ["a": 2, "b": 1])
    }

    @Test func filesRevisionCountsPerServer() {
        let app = state()
        app.filesChanged("a")
        app.filesChanged("a")
        app.filesChanged("b")
        #expect(app.filesRevision == ["a": 2, "b": 1])
    }

    @Test func sheetIDsAreDistinct() {
        let sheets: [ActiveSheet] = [
            .addServerChoice, .addServer, .importServer, .serverEula(serverID: "a"), .serverEula(serverID: "b"),
            .appUpdate, .javaManager, .versionUpgrade(serverID: "a"),
        ]
        #expect(Set(sheets.map(\.id)).count == sheets.count)
    }
}
