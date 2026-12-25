// SPDX-License-Identifier: MIT

import Darwin
import Foundation

/// Runs macOS's own archive tool, and stops it when it is no longer wanted.
enum LocalFileSystemArchiveProcess {
    private static let pollInterval: Duration = .milliseconds(10)
    private static let terminationGrace: Duration = .milliseconds(100)
    private static let maximumDiagnosticBytes = 4_096

    /// `check` and `monitor` run again and again until ditto ends; what they throw
    /// stops it. This returns or throws only once the process is gone. `failure`
    /// is the error for ditto giving up by itself.
    static func run(
        _ arguments: [String],
        failure: FilesError.Code,
        check: () throws -> Void,
        monitor: () throws -> Void
    ) throws {
        try check()
        try monitor()

        let errors = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.environment = ["LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        do {
            try process.run()
        } catch {
            throw FilesError(.failed, detail: "Could not start ditto: \(error.localizedDescription)")
        }

        let reader = errors.fileHandleForReading.fileDescriptor
        _ = fcntl(reader, F_SETFL, O_NONBLOCK)
        var diagnostic: [UInt8] = []
        do {
            while process.isRunning {
                try check()
                let started = ContinuousClock.now
                try monitor()
                drain(reader, into: &diagnostic)
                // Counting a large tree takes a while; spend most of the time waiting.
                pause(min(max(pollInterval, started.duration(to: .now) * 4), .milliseconds(500)))
            }
            // What ditto wrote last has not been looked at yet, even when it failed.
            try monitor()
            try check()
        } catch {
            stop(process)
            throw error
        }

        drain(reader, into: &diagnostic)
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let text = String(bytes: diagnostic, encoding: .utf8) ?? ""
            throw FilesError(
                failure,
                detail: "ditto ended with \(process.terminationStatus). "
                    + text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Empties the pipe, so ditto never waits for it, and keeps the start.
    private static func drain(_ descriptor: Int32, into diagnostic: inout [UInt8]) {
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            guard count > 0 else { return }
            diagnostic.append(contentsOf: buffer.prefix(min(count, maximumDiagnosticBytes - diagnostic.count)))
        }
    }

    private static func stop(_ process: Process) {
        process.terminate()
        let deadline = ContinuousClock.now + terminationGrace
        while process.isRunning, ContinuousClock.now < deadline { pause(pollInterval) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }

    private static func pause(_ duration: Duration) {
        usleep(useconds_t(duration / .microseconds(1)))
    }
}
