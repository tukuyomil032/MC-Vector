// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI
import UniformTypeIdentifiers

/// Java runtimes for the app (Settings › Java).
@MainActor
@Observable
final class JavaModel {
    struct Download: Equatable {
        let major: UInt32
        var phase: JavaInstallPhase = .download
        var fraction: Double?
        var operation: String = ""
    }

    private(set) var runtimes: [JavaRuntimeRecord] = []
    private(set) var releases: [JavaReleaseRecord] = []
    private(set) var offline = false
    private(set) var loaded = false
    private(set) var download: Download?
    /// Deleting or adding: one operation at a time, like the core's lock.
    private(set) var isWorking = false
    private var operation: JavaInstallOperation?

    var isBusy: Bool { Self.busy(download: download, isWorking: isWorking) }

    /// A download is running, or a delete or add is: one operation at a time, like the core's lock.
    nonisolated static func busy(download: Download?, isWorking: Bool) -> Bool {
        download != nil || isWorking
    }

    /// Newest major first, as the core lists them.
    nonisolated static func sortedRuntimes(_ list: [JavaRuntimeRecord]) -> [JavaRuntimeRecord] {
        list.sorted { $0.major > $1.major }
    }

    /// The releases to show, and whether they are the built-in offline list. Without an answer from the core, nothing is listed and the list is offline.
    nonisolated static func listing(_ available: JavaReleaseList?) -> (releases: [JavaReleaseRecord], offline: Bool) {
        (available?.releases ?? [], available?.offline ?? true)
    }

    /// How far a download has got; unknown until the core reports a size.
    nonisolated static func downloadFraction(downloaded: UInt64, total: UInt64) -> Double? {
        total > 0 ? Double(downloaded) / Double(total) : nil
    }

    func reload() async {
        async let runtimes = try? CoreClient.javaRuntimes()
        async let releases = try? CoreClient.javaAvailableReleases()
        let (list, available) = await (runtimes, releases)
        let listing = Self.listing(available)
        withAnimation(Motion.standard) {
            self.runtimes = Self.sortedRuntimes(list ?? [])
            self.releases = listing.releases
            offline = listing.offline
            loaded = true
        }
    }

    func install(_ major: UInt32, feedback: FeedbackCenter) async {
        guard !isBusy else { return }
        let operation = CoreClient.installJava(major: major)
        self.operation = operation
        withAnimation(Motion.standard) { download = Download(major: major, operation: operation.operationID) }
        let watcher = Task {
            for await event in operation.progress {
                withAnimation(Motion.value) {
                    download?.phase = event.phase
                    download?.fraction = Self.downloadFraction(downloaded: event.downloaded, total: event.total)
                }
            }
        }
        defer {
            watcher.cancel()
            self.operation = nil
            withAnimation(Motion.standard) { download = nil }
        }
        do {
            _ = try await operation.value()
            feedback.toast(.success, L10n.t("javaManager.toast.downloadSuccess", ["version": major]))
            feedback.notifyInBackground(title: L10n.t("javaManager.toast.downloadSuccess", ["version": major]))
        } catch  where error.code == "operation.cancelled" {
            // Cancelled by the user: nothing to report.
        } catch {
            feedback.showError(L10n.t("javaManager.toast.downloadFailed"), message: error.uiText)
        }
        await reload()
    }

    func cancelInstall() async {
        await operation?.cancel()
    }

    func delete(_ runtime: JavaRuntimeRecord, feedback: FeedbackCenter) async {
        guard !isBusy else { return }
        isWorking = true
        defer { isWorking = false }
        await Self.removeRuntime(major: runtime.major, feedback: feedback)
        await reload()
    }

    /// Removes the runtime of `major` through the core and tells the user how it went.
    static func removeRuntime(major: UInt32, feedback: FeedbackCenter) async {
        do {
            try await CoreClient.deleteJava(major: major)
            feedback.toast(.success, L10n.t("javaManager.toast.removed", ["version": major]))
        } catch {
            feedback.showError(
                L10n.t("javaManager.toast.removeFailed", ["version": major]), message: error.uiText)
        }
    }

    func addExisting(path: String, feedback: FeedbackCenter) async {
        guard !isBusy else { return }
        isWorking = true
        defer { isWorking = false }
        await Self.addRuntime(path: path, feedback: feedback)
        await reload()
    }

    /// Registers the picked Java through the core and tells the user how it went.
    static func addRuntime(path: String, feedback: FeedbackCenter) async {
        do {
            let runtime = try await CoreClient.addCustomJava(path: path)
            feedback.toast(.success, L10n.t("native.java.added", ["version": runtime.major]))
        } catch {
            feedback.showError(L10n.t("native.java.addFailed"), message: error.uiText)
        }
    }
}

/// Settings › Java: download Adoptium LTS runtimes, add an existing one, and
/// manage the installed runtimes the servers can use (React JavaManagerModal).
struct JavaPane: View {
    @Environment(FeedbackCenter.self) private var feedback
    @State private var model = JavaModel()
    @State private var pendingDelete: JavaRuntimeRecord?

    var body: some View {
        Form {
            Section {
                if !model.loaded {
                    HStack {
                        Spacer()
                        ProgressView().controlSize(.small)
                        Spacer()
                    }
                } else {
                    ForEach(model.releases, id: \.major) { release in
                        releaseRow(release)
                    }
                }
            } header: {
                Text(L10n.t("javaManager.availableVersions"))
                    .infoHint(L10n.help("javaManager.availableVersions") ?? "")
                    .id(L10n.t("javaManager.availableVersions"))
            } footer: {
                if model.offline {
                    Label(L10n.t("native.java.offline"), systemImage: "wifi.slash")
                }
            }

            Section {
                if JavaPaneRules.showsNoRuntimes(loaded: model.loaded, count: model.runtimes.count) {
                    Text(L10n.t("javaManager.noRuntimes")).foregroundStyle(.secondary)
                }
                ForEach(model.runtimes, id: \.path) { runtime in
                    runtimeRow(runtime)
                }
            } header: {
                HStack {
                    Text(L10n.t("javaManager.installedRuntimes"))
                        .infoHint(L10n.help("javaManager.installedRuntimes") ?? "")
                        .id(L10n.t("javaManager.installedRuntimes"))
                    Spacer()
                    Button(L10n.t("javaManager.manualSelect.button"), action: chooseExisting)
                        .glassButtonStyle()
                        .disabled(model.isBusy)
                        .help(L10n.t("javaManager.manualSelect.description"))
                }
            }
        }
        .formStyle(.grouped)
        .animation(Motion.standard, value: model.runtimes.map(\.path))
        .task { await model.reload() }
        .confirmationDialog(
            L10n.t("javaManager.confirm.deleteTitle"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { runtime in
            Button(L10n.t("common.delete"), role: .destructive) {
                Task { await model.delete(runtime, feedback: feedback) }
            }
            Button(L10n.t("common.cancel"), role: .cancel) {}
        } message: { runtime in
            Text(L10n.t("javaManager.confirm.uninstall", ["version": runtime.major]))
        }
    }

    // MARK: Rows

    @ViewBuilder private func releaseRow(_ release: JavaReleaseRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "cup.and.saucer.fill")
                .foregroundStyle(.orange)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("javaManager.versionTitle", ["version": release.major])).font(.body.weight(.medium))
                Text(L10n.t("native.java.lts")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch JavaPaneRules.releaseState(
                major: release.major, installed: release.installed, downloadingMajor: model.download?.major)
            {
            case .downloading:
                if let download = model.download {
                    DownloadProgress(download: download) { Task { await model.cancelInstall() } }
                        .transition(.opacity)
                }
            case .installed:
                Label(L10n.t("javaManager.installed"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .transition(.opacity)
            case .available:
                Button(L10n.t("javaManager.download"), systemImage: "arrow.down.circle") {
                    Task { await model.install(release.major, feedback: feedback) }
                }
                .glassButtonStyle()
                .disabled(model.isBusy)
                .transition(.opacity)
            }
        }
        .animation(Motion.standard, value: model.download)
    }

    @ViewBuilder private func runtimeRow(_ runtime: JavaRuntimeRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: JavaPaneRules.sourceSymbol(runtime.origin))
                .foregroundStyle(runtime.available ? Color.accentColor : .secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(L10n.t("javaManager.versionTitle", ["version": runtime.major])).font(.body.weight(.medium))
                    if let version = runtime.version {
                        Text(version).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(L10n.t(JavaPaneRules.sourceKey(runtime.origin)))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .foregroundStyle(.secondary)
                        .background(.quaternary, in: Capsule())
                }
                Text(runtime.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if !runtime.available {
                    Label(L10n.t("native.java.missing"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Menu {
                Button(L10n.t("native.serverSettings.showInFinder"), systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: runtime.executable)])
                }
                .disabled(!runtime.available)
                Button(L10n.t("native.java.copyPath"), systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(runtime.path, forType: .string)
                    feedback.toast(.success, L10n.t("javaManager.toast.pathCopied"))
                }
                Divider()
                Button(L10n.t("common.delete"), systemImage: "trash", role: .destructive) {
                    pendingDelete = runtime
                }
                .disabled(model.isBusy)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func chooseExisting() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("javaManager.manualSelect.title")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.addExisting(path: url.path, feedback: feedback) }
    }
}

/// Phase, a rolling percentage, a bar and Cancel for one Java download.
private struct DownloadProgress: View {
    let download: JavaModel.Download
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            RollingPercent(
                label: L10n.t(JavaPaneRules.phaseKey(download.phase)),
                fraction: JavaPaneRules.percentFraction(phase: download.phase, fraction: download.fraction)
            )
            .frame(width: 180)
            Button(L10n.t("common.cancel"), action: cancel).glassButtonStyle().controlSize(.small)
        }
    }
}

/// The Java pane's rules and texts, apart from its views.
enum JavaPaneRules {
    /// What a release row shows.
    enum ReleaseState: Equatable {
        case downloading
        case installed
        case available
    }

    /// A download of this major is shown first; then whether the release is installed.
    static func releaseState(major: UInt32, installed: Bool, downloadingMajor: UInt32?) -> ReleaseState {
        if downloadingMajor == major { return .downloading }
        return installed ? .installed : .available
    }

    /// The label under a download's progress, for each step.
    static func phaseKey(_ phase: JavaInstallPhase) -> String {
        switch phase {
        case .download: "javaManager.downloadingLabel"
        case .verify: "native.java.phase.verify"
        case .extract: "native.java.phase.extract"
        case .install: "native.java.phase.install"
        }
    }

    /// Only the download step shows a percentage; the other steps show their label alone.
    static func percentFraction(phase: JavaInstallPhase, fraction: Double?) -> Double? {
        phase == .download ? fraction : nil
    }

    /// Managed runtimes were downloaded by MC-Vector; custom ones were picked by the user.
    static func sourceKey(_ origin: JavaRuntimeOrigin) -> String {
        origin == .managed ? "native.java.managed" : "native.java.custom"
    }

    static func sourceSymbol(_ origin: JavaRuntimeOrigin) -> String {
        origin == .managed ? "shippingbox.fill" : "folder.fill"
    }

    /// The "no runtimes" line shows once the list has loaded and is empty.
    static func showsNoRuntimes(loaded: Bool, count: Int) -> Bool {
        loaded && count == 0
    }
}
