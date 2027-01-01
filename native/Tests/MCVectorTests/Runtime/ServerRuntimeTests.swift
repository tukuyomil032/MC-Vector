// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("ServerRuntime")
@MainActor
struct ServerRuntimeTests {
    private func runtime() -> (ServerRuntime, FeedbackCenter) {
        let feedback = FeedbackCenter()
        return (ServerRuntime(feedback: feedback), feedback)
    }

    // MARK: Status

    @Test func anUnknownServerIsOffline() {
        #expect(runtime().0.status(of: "nobody") == "offline")
    }

    @Test func liveStatusIsReported() {
        let (runtime, _) = runtime()
        runtime.setForCapture(serverID: "a", status: "online", lines: [], memory: 1024)
        #expect(runtime.status(of: "a") == "online")
        #expect(runtime.memoryBytes["a"] == 1024)
    }

    @Test func activeServersExcludeOfflineAndCrashedAndAreSorted() {
        let (runtime, _) = runtime()
        runtime.setForCapture(serverID: "c", status: "online", lines: [], memory: nil)
        runtime.setForCapture(serverID: "a", status: "starting", lines: [], memory: nil)
        runtime.setForCapture(serverID: "b", status: "crashed", lines: [], memory: nil)
        runtime.setForCapture(serverID: "d", status: "offline", lines: [], memory: nil)
        #expect(runtime.activeServerIDs == ["a", "c"])
    }

    // MARK: Console lines

    @Test func linesKeepTheirOrderLevelAndUniqueIDs() {
        let (runtime, _) = runtime()
        runtime.setForCapture(
            serverID: "a", status: "online", lines: [("one", .info), ("two", .warn), ("three", .error)], memory: nil)
        let lines = runtime.logs["a"] ?? []
        #expect(lines.map(\.text) == ["one", "two", "three"])
        #expect(lines.map(\.level) == [.info, .warn, .error])
        #expect(Set(lines.map(\.id)).count == 3)
        #expect(lines.map(\.id) == lines.map(\.id).sorted())
    }

    @Test func onlyTheNewestTwoThousandLinesAreKept() {
        let (runtime, _) = runtime()
        let lines = (0...ServerRuntime.maxLines).map { ("line \($0)", LogLevel.info) }
        runtime.setForCapture(serverID: "a", status: "online", lines: lines, memory: nil)
        let kept = runtime.logs["a"] ?? []
        #expect(kept.count == ServerRuntime.maxLines)
        #expect(kept.first?.text == "line 1")
        #expect(kept.last?.text == "line \(ServerRuntime.maxLines)")
    }

    @Test func clearingForgetsOneServersLines() {
        let (runtime, _) = runtime()
        runtime.setForCapture(serverID: "a", status: "online", lines: [("x", .info)], memory: nil)
        runtime.setForCapture(serverID: "b", status: "online", lines: [("y", .info)], memory: nil)
        runtime.clearLogs("a")
        #expect(runtime.logs["a"] == nil)
        #expect(runtime.logs["b"]?.count == 1)
    }

    // MARK: Actions and their gates

    @Test func startingARunningServerDoesNothing() async {
        let (runtime, feedback) = runtime()
        runtime.setForCapture(serverID: "a", status: "online", lines: [], memory: nil)
        await runtime.start("a")
        #expect(runtime.pendingEula == nil)
        #expect(feedback.modal == nil)
    }

    @Test func stoppingOrRestartingAStoppedServerDoesNothing() async {
        let (runtime, feedback) = runtime()
        await runtime.stop("a")
        await runtime.restart("a")
        #expect(runtime.status(of: "a") == "offline")
        #expect(feedback.modal == nil)
    }

    @Test func aServerCountsAsRestartingWhileItsJavaIsChecked() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        runtime.setForCapture(serverID: TestCore.serverID, status: "online", lines: [], memory: nil)
        let first = Task { await runtime.restart(TestCore.serverID) }
        // It runs up to its first wait, the Java check: a second click now finds it restarting.
        await Task.yield()
        #expect(runtime.status(of: TestCore.serverID) == "restarting")
        await first.value
        #expect(runtime.status(of: TestCore.serverID) == "online")
    }

    @Test func startWithoutTheEulaAsksForItFirst() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        await runtime.start(TestCore.noEulaServerID)
        #expect(runtime.pendingEula == ServerRuntime.PendingEula(serverID: TestCore.noEulaServerID, action: .start))
        #expect(runtime.status(of: TestCore.noEulaServerID) == "offline")
    }

    @Test func decliningTheEulaForgetsTheStart() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        await runtime.start(TestCore.noEulaServerID)
        runtime.declineEula()
        #expect(runtime.pendingEula == nil)
    }

    @Test func resumingWithNothingPendingDoesNothing() async {
        let (runtime, _) = runtime()
        await runtime.resumeAfterEula()
        #expect(runtime.pendingEula == nil)
    }

    /// The alert clears `pendingJava` as it closes, before its button's task runs.
    @Test func theJavaAnswerCountsAfterItsAlertHasClosed() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        let question = ServerRuntime.PendingJava(
            serverID: TestCore.noEulaServerID, action: .start, required: 21, systemMajor: 17)
        runtime.pendingJava = question
        runtime.pendingJava = nil
        await runtime.startWithSystemJava(question)
        // The start went on: it got as far as the next question.
        #expect(runtime.pendingEula?.serverID == TestCore.noEulaServerID)
    }

    @Test func toggleStartsAStoppedServerAndAsksForTheEula() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        await runtime.toggle(TestCore.noEulaServerID)
        #expect(runtime.pendingEula?.action == .start)
    }

    @Test func toggleLeavesAChangingServerAlone() async {
        let (runtime, _) = runtime()
        runtime.setForCapture(serverID: "a", status: "stopping", lines: [], memory: nil)
        await runtime.toggle("a")
        #expect(runtime.status(of: "a") == "stopping")
        #expect(runtime.pendingEula == nil)
    }

    @Test func sendingToAServerThatIsNotRunningThrows() async throws {
        _ = try TestCore.dataDirectory()
        let (runtime, _) = runtime()
        await #expect(throws: CoreError.self) { try await runtime.send("list", to: TestCore.serverID) }
    }

    // MARK: Crashes

    private func change(_ serverID: String, _ status: ServerRunStatus, expected: Bool = false) -> StatusChange {
        StatusChange(serverId: serverID, generation: 1, status: status, expected: expected)
    }

    /// A runtime that knows one server and keeps its notifications.
    private func runtime(with server: ServerProfile) -> (ServerRuntime, FeedbackCenter, Posted) {
        let (runtime, feedback) = runtime()
        let posted = Posted()
        runtime.serverProfile = { $0 == server.id ? server : nil }
        runtime.notify = { title, _ in posted.titles.append(title) }
        runtime.restartDelayUnit = .milliseconds(1)
        return (runtime, feedback, posted)
    }

    @MainActor private final class Posted { var titles: [String] = [] }

    @Test func crashAndStartNotificationsFollowTheSettings() {
        let (loud, _, loudPosted) = runtime(with: Fixtures.server("a", notifyOnCrash: true, notifyOnStart: true))
        loud.receive(change("a", .online))
        loud.receive(change("a", .crashed))
        #expect(loudPosted.titles == ["Server a", L10n.t("native.server.crashed", ["name": "Server a"])])

        let (quiet, feedback, quietPosted) = runtime(
            with: Fixtures.server("a", notifyOnCrash: false, notifyOnStart: false))
        quiet.receive(change("a", .online))
        quiet.receive(change("a", .crashed))
        #expect(quietPosted.titles.isEmpty)
        #expect(feedback.toast?.title == L10n.t("native.server.crashed", ["name": "Server a"]))
    }

    /// Starts reach the EULA question here, so no process runs.
    @Test(arguments: [ServerRunStatus.crashed, .offline])
    func aServerThatWentDownByItselfStartsAgain(status: ServerRunStatus) async throws {
        _ = try TestCore.dataDirectory()
        let id = TestCore.noEulaServerID
        let server = Fixtures.server(id, autoRestart: AutoRestart(maxAttempts: 1, delaySeconds: 1))
        let (runtime, feedback, _) = runtime(with: server)
        runtime.receive(change(id, .online))
        runtime.receive(change(id, status))
        #expect(feedback.toast?.kind == .warning)
        for _ in 0..<200 where runtime.pendingEula == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(runtime.pendingEula == ServerRuntime.PendingEula(serverID: id, action: .start))

        runtime.declineEula()
        runtime.receive(change(id, status))
        #expect(feedback.toast?.title == L10n.t("server.toast.autoRestartLimitReached", ["name": server.name]))
        try await Task.sleep(for: .milliseconds(50))
        #expect(runtime.pendingEula == nil)
    }

    @Test func aRequestedStopIsNotRestarted() async throws {
        _ = try TestCore.dataDirectory()
        let id = TestCore.noEulaServerID
        let (runtime, feedback, _) = runtime(
            with: Fixtures.server(id, autoRestart: AutoRestart(maxAttempts: 3, delaySeconds: 1)))
        runtime.receive(change(id, .online))
        runtime.receive(change(id, .offline, expected: true))
        try await Task.sleep(for: .milliseconds(50))
        #expect(runtime.pendingEula == nil)
        #expect(feedback.toast == nil)
    }

    @Test func turningTheSettingOffEndsAWaitingRestart() async throws {
        _ = try TestCore.dataDirectory()
        let id = TestCore.noEulaServerID
        let (runtime, _, _) = runtime(
            with: Fixtures.server(id, autoRestart: AutoRestart(maxAttempts: 3, delaySeconds: 20)))
        runtime.receive(change(id, .crashed))
        runtime.serverProfile = { _ in Fixtures.server(id) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(runtime.pendingEula == nil)
        #expect(runtime.status(of: id) == "crashed")
    }

    @Test func aPendingJavaIsIdentifiedByItsServer() {
        let pending = ServerRuntime.PendingJava(serverID: "a", action: .restart, required: 21, systemMajor: 17)
        #expect(pending.id == "a")
    }

    @Test func theHighCpuCooldownIsFiveMinutes() {
        #expect(ServerRuntime.highCpuCooldown == 300)
    }
}
