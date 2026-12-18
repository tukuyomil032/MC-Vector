// SPDX-License-Identifier: AGPL-3.0-only
// Runs bounded provider CLI subprocesses and drains both output streams concurrently.
import Darwin
import Foundation

struct ProcessOutput: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: Data
}

enum ProcessOutputError: Error, Equatable, Sendable {
    case launchFailed
    case timedOut
}

/// Runs short subprocesses while draining stdout and stderr concurrently.
final class ProcessOutputRunner: @unchecked Sendable {
    private enum Stream { case stdout, stderr }

    private let process = Process()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private let outputLock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private var timedOut = false
    private let executableURL: URL
    private let arguments: [String]
    private let environment: [String: String]
    private let timeout: TimeInterval

    init(executableURL: URL, arguments: [String], environment: [String: String], timeout: TimeInterval) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
        self.timeout = timeout
    }

    /// Compatibility wrapper: launch failures and timeouts both continue to return `nil`.
    func run() -> ProcessOutput? {
        try? runChecked()
    }

    /// Returns captured output for any exit status, throwing only when launch or timeout fails.
    func runChecked() throws -> ProcessOutput {
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            try? stdout.fileHandleForWriting.close()
            try? stderr.fileHandleForWriting.close()
            throw ProcessOutputError.launchFailed
        }

        // The parent must close its copies of the write ends so the readers see EOF once
        // the child (and any inherited writers) close their descriptors.
        try? stdout.fileHandleForWriting.close()
        try? stderr.fileHandleForWriting.close()

        let readers = DispatchGroup()
        readers.enter()
        DispatchQueue.global(qos: .utility).async { [self] in
            append(stdout.fileHandleForReading.readDataToEndOfFile(), to: .stdout)
            readers.leave()
        }
        readers.enter()
        DispatchQueue.global(qos: .utility).async { [self] in
            append(stderr.fileHandleForReading.readDataToEndOfFile(), to: .stderr)
            readers.leave()
        }

        let timeoutTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timeoutTimer.schedule(deadline: .now() + max(timeout, 0))
        timeoutTimer.setEventHandler { [self] in
            guard process.isRunning else { return }
            outputLock.lock()
            timedOut = true
            outputLock.unlock()

            process.terminate()
            // A CLI can ignore SIGTERM. Keep the advertised timeout bounded by escalating
            // after a short grace period, while checking the Process before signaling.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(250)) { [self] in
                guard process.isRunning else { return }
                _ = kill(process.processIdentifier, SIGKILL)
            }
        }
        timeoutTimer.resume()

        process.waitUntilExit()
        timeoutTimer.cancel()
        // Some CLIs spawn descendants that inherit stdout or stderr. Do not let those
        // inherited descriptors keep this synchronous runner alive indefinitely.
        guard readers.wait(timeout: .now() + .milliseconds(500)) == .success else {
            throw ProcessOutputError.timedOut
        }

        outputLock.lock()
        let output = ProcessOutput(status: process.terminationStatus, stdout: stdoutData, stderr: stderrData)
        let didTimeOut = timedOut
        outputLock.unlock()

        guard !didTimeOut else { throw ProcessOutputError.timedOut }
        return output
    }

    private func append(_ data: Data, to stream: Stream) {
        guard !data.isEmpty else { return }
        outputLock.lock()
        switch stream {
        case .stdout: stdoutData.append(data)
        case .stderr: stderrData.append(data)
        }
        outputLock.unlock()
    }
}
