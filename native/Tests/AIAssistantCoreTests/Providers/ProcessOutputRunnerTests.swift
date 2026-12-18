// SPDX-License-Identifier: AGPL-3.0-only
// Provider subprocess output, status, launch, and timeout behavior tests.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct ProcessOutputRunnerTests {
    @Test func checkedRunCapturesLargeConcurrentStreamsAndKeepsNonzeroStatus() throws {
        let script = """
            (/usr/bin/yes x | /usr/bin/head -c 1048576) &
            (/usr/bin/yes y | /usr/bin/head -c 1048576 >&2) &
            wait
            exit 23
            """
        let runner = makeRunner(arguments: ["-c", script], timeout: 5)

        let result = try runner.runChecked()

        #expect(result.status == 23)
        #expect(result.stdout.count == 1_048_576)
        #expect(result.stderr.count == 1_048_576)
        #expect(result.stdout.first == Character("x").asciiValue)
        #expect(result.stderr.first == Character("y").asciiValue)
    }

    @Test func checkedRunDistinguishesLaunchFailure() {
        let runner = ProcessOutputRunner(
            executableURL: URL(fileURLWithPath: "/missing/provider-executable-\(UUID().uuidString)"),
            arguments: [],
            environment: [:],
            timeout: 1
        )

        do {
            _ = try runner.runChecked()
            Issue.record("Expected a launch failure")
        } catch let error as ProcessOutputError {
            #expect(error == .launchFailed)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func checkedRunDistinguishesTimeoutEvenWhenProcessIgnoresTermination() {
        let runner = makeRunner(arguments: ["-c", "trap '' TERM; while :; do :; done"], timeout: 0.05)

        do {
            _ = try runner.runChecked()
            Issue.record("Expected a timeout")
        } catch let error as ProcessOutputError {
            #expect(error == .timedOut)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func makeRunner(arguments: [String], timeout: TimeInterval) -> ProcessOutputRunner {
        ProcessOutputRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: arguments,
            environment: ProcessInfo.processInfo.environment,
            timeout: timeout
        )
    }
}
