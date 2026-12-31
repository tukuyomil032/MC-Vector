// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Observation

/// Running servers as the UI sees them (React `serverStore` runtime status,
/// `consoleStore` and `use-server-process-actions`): live status from the
/// core, the optimistic starting/stopping/restarting states, console lines
/// and memory, and the start/stop/restart actions with the EULA gate.
@MainActor
@Observable
final class ServerRuntime {
    /// One console line kept for the Console view.
    struct Entry: Identifiable, Equatable {
        let id: Int
        let text: String
        let level: LogLevel
        let isStderr: Bool
    }

    /// React keeps 2000 lines per server and drops the oldest.
    static let maxLines = 2_000

    /// A start or restart waiting for the EULA sheet.
    struct PendingEula: Equatable {
        enum Action { case start, restart }
        let serverID: String
        let action: Action
    }

    private(set) var liveStatus: [String: String] = [:]
    private(set) var transitional: [String: String] = [:]
    private(set) var logs: [String: [Entry]] = [:]
    private(set) var memoryBytes: [String: UInt64] = [:]
    /// The newest metric window per server and when it arrived (for uptime).
    private(set) var metrics: [String: MetricSnapshot] = [:]
    private(set) var metricsReceivedAt: [String: Date] = [:]
    /// Last high-CPU notification per server (React: 5-minute cooldown).
    private var lastHighCpuNotice: [String: Date] = [:]
    static let highCpuCooldown: TimeInterval = 5 * 60
    private(set) var pendingEula: PendingEula?

    /// A start or restart under Automatic Java when no installed or system Java
    /// is new enough: the user picks download, system Java or cancel.
    struct PendingJava: Equatable, Identifiable {
        let serverID: String
        let action: PendingEula.Action
        let required: UInt32
        let systemMajor: UInt32?
        var id: String { serverID }
    }

    var pendingJava: PendingJava?
    /// Java being downloaded for a waiting start: the server, the major and
    /// 0...1 (nil while the size is unknown). The toolbar shows it.
    private(set) var javaDownload: (serverID: String, major: UInt32, fraction: Double?)?
    /// Starts that already passed the Java check (the user chose system Java).
    private var javaCheckPassed: Set<String> = []
    private var nextEntryID = 0

    private let feedback: FeedbackCenter
    /// Profiles for names and notification settings; set by the shell.
    var serverProfile: (String) -> ServerProfile? = { _ in nil }

    private func serverName(_ serverID: String) -> String {
        serverProfile(serverID)?.name ?? serverID
    }

    init(feedback: FeedbackCenter) {
        self.feedback = feedback
    }

    /// Starts listening to the core. Call once.
    func subscribe() {
        CoreClient.subscribeServerEvents(RuntimeObserver(runtime: self))
    }

    // MARK: Status

    /// React's status string: an optimistic state wins, then the live one.
    func status(of serverID: String) -> String {
        transitional[serverID] ?? liveStatus[serverID] ?? "offline"
    }

    /// Servers that make quitting ask first (React: not offline and not crashed).
    var activeServerIDs: [String] {
        Set(liveStatus.keys).union(transitional.keys)
            .filter { !["offline", "crashed"].contains(status(of: $0)) }
            .sorted()
    }

    // MARK: Actions (React use-server-process-actions + use-server-eula-gate)

    func start(_ serverID: String) async {
        guard ServerStatusStyle.canStart(status(of: serverID)) else { return }
        guard ensureEula(serverID, then: .start) else { return }
        // Starting from here: the Java check awaits, and a second click must
        // not slip past the status guard meanwhile.
        transitional[serverID] = "starting"
        guard await ensureJava(serverID, then: .start) else {
            transitional[serverID] = nil
            return
        }
        do throws(CoreError) {
            try await CoreClient.startServer(id: serverID)
        } catch {
            transitional[serverID] = nil
            if error.code == "server.eula_required" {
                pendingEula = PendingEula(serverID: serverID, action: .start)
            } else {
                feedback.showError(L10n.t("native.server.startFailed"), message: error.uiText)
            }
            return
        }
        transitional[serverID] = nil
    }

    func stop(_ serverID: String) async {
        guard status(of: serverID) == "online" else { return }
        transitional[serverID] = "stopping"
        defer { transitional[serverID] = nil }
        do throws(CoreError) {
            try await CoreClient.stopServer(id: serverID)
        } catch {
            feedback.showError(L10n.t("native.server.stopFailed"), message: error.uiText)
        }
    }

    func restart(_ serverID: String) async {
        guard status(of: serverID) == "online" else { return }
        guard ensureEula(serverID, then: .restart) else { return }
        // Before the Java check, as in start: a second click must not restart it again.
        transitional[serverID] = "restarting"
        defer { transitional[serverID] = nil }
        guard await ensureJava(serverID, then: .restart) else { return }
        do throws(CoreError) {
            try await CoreClient.restartServer(id: serverID)
        } catch {
            if error.code == "server.eula_required" {
                pendingEula = PendingEula(serverID: serverID, action: .restart)
            } else {
                feedback.showError(L10n.t("native.server.restartFailed"), message: error.uiText)
            }
        }
    }

    /// ⌘⇧S: stop a running server, start a stopped one.
    func toggle(_ serverID: String) async {
        let current = status(of: serverID)
        if current == "online" {
            await stop(serverID)
        } else if ServerStatusStyle.canStart(current) {
            await start(serverID)
        }
    }

    /// Sends a console command. Throws so the Console keeps the input on failure.
    func send(_ command: String, to serverID: String) async throws(CoreError) {
        try await CoreClient.sendCommand(id: serverID, command: command)
    }

    // MARK: Java

    /// True when the server can start with a suitable Java; otherwise asks.
    /// Only Automatic servers can be missing one; explicit choices pass.
    private func ensureJava(_ serverID: String, then action: PendingEula.Action) async -> Bool {
        if javaCheckPassed.remove(serverID) != nil { return true }
        guard let resolution = try? await CoreClient.resolveJava(serverID: serverID),
            case .missing(let required, let systemMajor) = resolution.choice
        else { return true }
        pendingJava = PendingJava(serverID: serverID, action: action, required: required, systemMajor: systemMajor)
        return false
    }

    private func resume(_ pending: PendingJava) async {
        javaCheckPassed.insert(pending.serverID)
        switch pending.action {
        case .start: await start(pending.serverID)
        case .restart: await restart(pending.serverID)
        }
        javaCheckPassed.remove(pending.serverID)
    }

    /// Starts with the system `java` although it is too old (the user chose to). The question is
    /// passed in: its alert has cleared `pendingJava` by the time a button's task runs.
    func startWithSystemJava(_ pending: PendingJava) async {
        pendingJava = nil
        await resume(pending)
    }

    /// Downloads the required Java, which Automatic then picks, and starts.
    func downloadJavaAndStart(_ pending: PendingJava) async {
        pendingJava = nil
        let operation = CoreClient.installJava(major: pending.required)
        javaDownload = (pending.serverID, pending.required, nil)
        feedback.toast(.info, L10n.t("native.java.downloading", ["major": pending.required]))
        let watcher = Task {
            for await event in operation.progress where event.total > 0 {
                javaDownload = (pending.serverID, pending.required, Double(event.downloaded) / Double(event.total))
            }
        }
        defer {
            watcher.cancel()
            javaDownload = nil
        }
        do {
            _ = try await operation.value()
            feedback.toast(.success, L10n.t("javaManager.toast.downloadSuccess", ["version": pending.required]))
        } catch {
            feedback.showError(L10n.t("javaManager.toast.downloadFailed"), message: error.uiText)
            return
        }
        await resume(pending)
    }

    // MARK: EULA

    /// True when the EULA is accepted; otherwise asks for it and returns false.
    private func ensureEula(_ serverID: String, then action: PendingEula.Action) -> Bool {
        let status = try? CoreClient.serverEulaStatus(id: serverID)
        if status?.accepted == true { return true }
        pendingEula = PendingEula(serverID: serverID, action: action)
        return false
    }

    /// The EULA sheet saved eula.txt: run the waiting start or restart.
    func resumeAfterEula() async {
        guard let pending = pendingEula else { return }
        pendingEula = nil
        switch pending.action {
        case .start: await start(pending.serverID)
        case .restart: await restart(pending.serverID)
        }
    }

    func declineEula() {
        pendingEula = nil
    }

    // MARK: Console

    func clearLogs(_ serverID: String) {
        logs[serverID] = nil
    }

    // MARK: Events from the core (main queue, in order)

    fileprivate func receive(_ line: ConsoleLine) {
        nextEntryID += 1
        var lines = logs[line.serverId, default: []]
        lines.append(Entry(id: nextEntryID, text: line.text, level: line.level, isStderr: line.isStderr))
        if lines.count > Self.maxLines {
            lines.removeFirst(lines.count - Self.maxLines)
        }
        logs[line.serverId] = lines
    }

    fileprivate func receive(_ change: StatusChange) {
        switch change.status {
        case .online:
            liveStatus[change.serverId] = "online"
            let serverID = change.serverId
            Task { await refreshMetrics(serverID) }
        case .offline:
            liveStatus[change.serverId] = "offline"
            clearMetrics(change.serverId)
        case .crashed:
            liveStatus[change.serverId] = "crashed"
            clearMetrics(change.serverId)
            if !change.expected {
                let name = serverName(change.serverId)
                feedback.toast(.error, L10n.t("native.server.crashed", ["name": name]))
                feedback.notifyInBackground(
                    title: L10n.t("native.server.crashed", ["name": name]),
                    body: ""
                )
            }
        }
    }

    fileprivate func receive(_ sample: StatsSample) {
        guard liveStatus[sample.serverId] == "online" else { return }
        memoryBytes[sample.serverId] = sample.memoryBytes
        noticeHighCpu(sample)
    }

    /// Keeps the newest snapshot of the current generation (React metric store).
    fileprivate func receive(_ snapshot: MetricSnapshot) {
        let serverID = snapshot.serverId
        guard liveStatus[serverID] == "online" else { return }
        if let shown = metrics[serverID],
            shown.generation == snapshot.generation, shown.sequence >= snapshot.sequence
        {
            return
        }
        metrics[serverID] = snapshot
        metricsReceivedAt[serverID] = Date()
    }

    /// Fills the window after a start, or when the dashboard opens.
    func refreshMetrics(_ serverID: String) async {
        if let snapshot = await CoreClient.serverMetricHistory(id: serverID) {
            receive(snapshot)
        }
    }

    private func clearMetrics(_ serverID: String) {
        memoryBytes[serverID] = nil
        metrics[serverID] = nil
        metricsReceivedAt[serverID] = nil
    }

    /// React notifies only while its dashboard is open; here it works on any view.
    private func noticeHighCpu(_ sample: StatsSample) {
        guard let profile = serverProfile(sample.serverId), profile.notifyOnHighCpu else { return }
        let threshold = profile.notifyHighCpuThreshold ?? 90
        guard Double(sample.cpu) >= threshold else { return }
        if let last = lastHighCpuNotice[sample.serverId], Date().timeIntervalSince(last) < Self.highCpuCooldown {
            return
        }
        lastHighCpuNotice[sample.serverId] = Date()
        feedback.notifyInBackground(
            title: L10n.t("server.notification.highCpu"),
            body: "\(profile.name): \(Int(sample.cpu.rounded()))%"
        )
        #if DEBUG
            CaptureState.note("[capture] high cpu notice: \(profile.name) \(Int(sample.cpu.rounded()))%")
        #endif
    }

    #if DEBUG
        /// Capture tooling: fills a server's console and status without a process.
        func setForCapture(serverID: String, status: String, lines: [(String, LogLevel)], memory: UInt64?) {
            liveStatus[serverID] = status
            memoryBytes[serverID] = memory
            logs[serverID] = []
            for (text, level) in lines { appendForCapture(serverID: serverID, text: text, level: level) }
        }

        /// Capture tooling: one more console line.
        func appendForCapture(serverID: String, text: String, level: LogLevel = .info) {
            receive(ConsoleLine(serverId: serverID, generation: 1, text: text, level: level, isStderr: false))
        }
    #endif
}

/// Hops core callbacks onto the main queue in arrival order.
private final class RuntimeObserver: ServerEventObserver, @unchecked Sendable {
    private weak var runtime: ServerRuntime?

    init(runtime: ServerRuntime) {
        self.runtime = runtime
    }

    func onConsole(line: ConsoleLine) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.runtime?.receive(line) }
        }
    }

    func onStatus(change: StatusChange) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.runtime?.receive(change) }
        }
    }

    func onMetrics(snapshot: MetricSnapshot) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.runtime?.receive(snapshot) }
        }
    }

    func onStats(sample: StatsSample) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.runtime?.receive(sample) }
        }
    }
}
