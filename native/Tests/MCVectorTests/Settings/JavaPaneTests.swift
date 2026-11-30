// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// JavaPane and JavaModel. reload() is never called here: it lists the Adoptium
/// releases from the network, and install() downloads a JDK, so neither runs.
/// Removing and adding go through the real core, on the failures the core
/// answers before it starts any Java: a major it refuses, and paths that are
/// empty, missing, or not a Java executable. Serialized, as they share the core's
/// Java registry.
@Suite("JavaPane", .serialized)
@MainActor
struct JavaPaneTests {
    private func runtime(_ major: UInt32) -> JavaRuntimeRecord {
        JavaRuntimeRecord(
            major: major, version: nil, name: "Java \(major)", path: "/java/\(major)",
            executable: "/java/\(major)/bin/java", vendor: nil, origin: .managed, available: true)
    }

    private func download(_ major: UInt32) -> JavaModel.Download {
        JavaModel.Download(major: major)
    }

    // MARK: Model

    @Test func aNewModelIsIdleAndNothingIsLoaded() {
        let model = JavaModel()
        #expect(!model.isBusy)
        #expect(!model.loaded)
        #expect(model.runtimes.isEmpty)
        #expect(model.releases.isEmpty)
        #expect(model.download == nil)
    }

    @Test func aDownloadOrAnotherOperationMakesTheModelBusy() {
        #expect(!JavaModel.busy(download: nil, isWorking: false))
        #expect(JavaModel.busy(download: nil, isWorking: true))
        #expect(JavaModel.busy(download: download(21), isWorking: false))
        #expect(JavaModel.busy(download: download(21), isWorking: true))
    }

    @Test func runtimesAreListedNewestMajorFirst() {
        #expect(JavaModel.sortedRuntimes([runtime(8), runtime(21), runtime(17)]).map(\.major) == [21, 17, 8])
        #expect(JavaModel.sortedRuntimes([]).isEmpty)
    }

    @Test func withoutAnAnswerFromTheCoreNothingIsListedAndItIsOffline() {
        let none = JavaModel.listing(nil)
        #expect(none.releases.isEmpty)
        #expect(none.offline)
    }

    @Test func theCoresReleasesAreShownWithItsOfflineFlag() {
        let releases = [JavaReleaseRecord(major: 21, installed: true), JavaReleaseRecord(major: 25, installed: false)]

        let online = JavaModel.listing(JavaReleaseList(releases: releases, offline: false))
        #expect(online.releases == releases)
        #expect(!online.offline)

        let builtIn = JavaModel.listing(JavaReleaseList(releases: releases, offline: true))
        #expect(builtIn.releases == releases)
        #expect(builtIn.offline)
    }

    @Test func aDownloadsProgressIsAFractionOnlyWhenItsSizeIsKnown() {
        #expect(JavaModel.downloadFraction(downloaded: 0, total: 0) == nil)
        #expect(JavaModel.downloadFraction(downloaded: 5, total: 0) == nil)
        #expect(JavaModel.downloadFraction(downloaded: 0, total: 100) == 0)
        #expect(JavaModel.downloadFraction(downloaded: 25, total: 100) == 0.25)
        #expect(JavaModel.downloadFraction(downloaded: 100, total: 100) == 1)
    }

    // MARK: Removing and adding through the core

    @Test func aRemovalTheCoreRefusesIsReportedAsAnError() async throws {
        _ = try TestCore.dataDirectory()
        let feedback = FeedbackCenter()

        // Major 0 is outside the core's 1...99 range, so it is refused before anything is removed.
        await JavaModel.removeRuntime(major: 0, feedback: feedback)

        let request = try #require(await FeedbackDriver.error(feedback))
        #expect(request.title == L10n.t("javaManager.toast.removeFailed", ["version": 0]))
        #expect(request.message?.isEmpty == false)
        #expect(feedback.toast == nil)
    }

    @Test func removingAMajorThatIsNotRegisteredSucceeds() async throws {
        _ = try TestCore.dataDirectory()
        let feedback = FeedbackCenter()

        // Nothing is registered for 98, so the core has nothing to remove and reports success.
        await JavaModel.removeRuntime(major: 98, feedback: feedback)

        #expect(feedback.modal == nil)
        #expect(feedback.toast?.kind == .success)
        #expect(feedback.toast?.title == L10n.t("javaManager.toast.removed", ["version": 98]))
    }

    @Test func aPathThatIsNotAJavaRuntimeIsRefusedBeforeAnyJavaRuns() async throws {
        _ = try TestCore.dataDirectory()
        let missing = TestDirectory.run.appendingPathComponent("no-java-here/java").path

        // Empty, the bare command name, and a path that does not exist: all fail before the core probes Java.
        for path in ["", "java", missing] {
            let feedback = FeedbackCenter()
            await JavaModel.addRuntime(path: path, feedback: feedback)

            let request = try #require(await FeedbackDriver.error(feedback))
            #expect(request.title == L10n.t("native.java.addFailed"), "\(path)")
            #expect(feedback.toast == nil, "\(path)")
        }
    }

    // MARK: Rows

    @Test func aReleaseIsShownAsDownloadingFirstThenByWhetherItIsInstalled() {
        #expect(JavaPaneRules.releaseState(major: 21, installed: false, downloadingMajor: 21) == .downloading)
        #expect(JavaPaneRules.releaseState(major: 21, installed: true, downloadingMajor: 21) == .downloading)
        #expect(JavaPaneRules.releaseState(major: 21, installed: true, downloadingMajor: 17) == .installed)
        #expect(JavaPaneRules.releaseState(major: 21, installed: true, downloadingMajor: nil) == .installed)
        #expect(JavaPaneRules.releaseState(major: 21, installed: false, downloadingMajor: 17) == .available)
        #expect(JavaPaneRules.releaseState(major: 21, installed: false, downloadingMajor: nil) == .available)
    }

    @Test func eachInstallStepHasItsOwnLabel() {
        #expect(JavaPaneRules.phaseKey(.download) == "javaManager.downloadingLabel")
        #expect(JavaPaneRules.phaseKey(.verify) == "native.java.phase.verify")
        #expect(JavaPaneRules.phaseKey(.extract) == "native.java.phase.extract")
        #expect(JavaPaneRules.phaseKey(.install) == "native.java.phase.install")
    }

    @Test func thePercentageShowsOnlyWhileDownloading() {
        #expect(JavaPaneRules.percentFraction(phase: .download, fraction: 0.4) == 0.4)
        #expect(JavaPaneRules.percentFraction(phase: .download, fraction: nil) == nil)
        #expect(JavaPaneRules.percentFraction(phase: .verify, fraction: 0.4) == nil)
        #expect(JavaPaneRules.percentFraction(phase: .extract, fraction: 0.4) == nil)
        #expect(JavaPaneRules.percentFraction(phase: .install, fraction: 0.4) == nil)
    }

    @Test func aRuntimeShowsWhetherMCVectorDownloadedItOrTheUserAddedIt() {
        #expect(JavaPaneRules.sourceKey(.managed) == "native.java.managed")
        #expect(JavaPaneRules.sourceKey(.custom) == "native.java.custom")
        #expect(JavaPaneRules.sourceSymbol(.managed) == "shippingbox.fill")
        #expect(JavaPaneRules.sourceSymbol(.custom) == "folder.fill")
    }

    @Test func theEmptyLineShowsOnlyOnceTheListIsLoadedAndHasNothing() {
        #expect(!JavaPaneRules.showsNoRuntimes(loaded: false, count: 0))
        #expect(JavaPaneRules.showsNoRuntimes(loaded: true, count: 0))
        #expect(!JavaPaneRules.showsNoRuntimes(loaded: true, count: 1))
    }

    @Test func everyKeyThePaneUsesHasJapaneseText() {
        let keys = [
            "javaManager.availableVersions", "native.help.javaManager.availableVersions",
            "javaManager.installedRuntimes", "native.help.javaManager.installedRuntimes",
            "javaManager.noRuntimes", "javaManager.manualSelect.button", "javaManager.manualSelect.description",
            "javaManager.manualSelect.title", "javaManager.confirm.deleteTitle", "javaManager.confirm.uninstall",
            "common.delete", "common.cancel", "native.java.offline", "javaManager.versionTitle", "native.java.lts",
            "javaManager.installed", "javaManager.download", "javaManager.downloadingLabel",
            "native.java.phase.verify", "native.java.phase.extract", "native.java.phase.install",
            "native.java.managed", "native.java.custom", "native.java.missing",
            "native.serverSettings.showInFinder", "native.java.copyPath", "javaManager.toast.pathCopied",
            "javaManager.toast.downloadSuccess", "javaManager.toast.downloadFailed", "javaManager.toast.removed",
            "javaManager.toast.removeFailed", "native.java.added", "native.java.addFailed",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
