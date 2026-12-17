// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Resolve Claude and Codex CLI executables. Not the original Droppy Code.
import Foundation

public enum ExecutableResolutionSource: String, Equatable, Sendable {
    case settingsOverride
    case environmentOverride
    case loginShell
    case knownLocation
    case path
}

public struct ResolvedExecutable: Equatable, Sendable {
    public let url: URL
    public let version: String?
    public let source: ExecutableResolutionSource

    public init(
        url: URL,
        version: String?,
        source: ExecutableResolutionSource
    ) {
        self.url = url.standardizedFileURL
        self.version = version
        self.source = source
    }
}

struct LoginShellSnapshot: Equatable, Sendable {
    var path: String
    var commandPath: String?
    var npmGlobalPrefix: String? = nil
    var pnpmGlobalBin: String? = nil
}

struct ProviderExecutableResolution: Sendable {
    var executable: ResolvedExecutable?
    var loginPath: String?
}

/// Looks up provider CLIs in app settings, the user's login shell, and common installer locations.
struct ProviderExecutableResolver {
    typealias ShellLookup = @Sendable (String) async -> LoginShellSnapshot?
    typealias VersionLookup = @Sendable (URL) async -> String?
    typealias ExecutableFileCheck = @Sendable (String) -> Bool

    private let homeDirectory: URL
    private let environment: [String: String]
    private let shellLookup: ShellLookup
    private let versionLookup: VersionLookup
    private let executableFileCheck: ExecutableFileCheck

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        shellLookup: ShellLookup? = nil,
        versionLookup: VersionLookup? = nil,
        executableFileCheck: ExecutableFileCheck? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
        self.shellLookup = shellLookup ?? LoginShellLookup.snapshot
        self.versionLookup = versionLookup ?? ProviderExecutableResolver.readVersion
        self.executableFileCheck = executableFileCheck ?? ExecutableFileCache.shared.isExecutableFile(atPath:)
    }

    func resolve(
        provider: ProviderKind,
        settingsOverride: String,
        environmentOverride: String?
    ) async -> ProviderExecutableResolution {
        guard let executableName = provider.executableName else {
            return ProviderExecutableResolution(executable: nil, loginPath: nil)
        }
        // Keep this to one login-shell process per resolution. It supplies both the provider
        // command lookup and the PATH that child CLI processes need after launch.
        let login = await shellLookup(executableName)
        let loginPath = login?.path.nilIfBlank
        let searchPath = loginPath ?? environment["PATH"] ?? ""
        let knownDirectories = knownExecutableDirectories(login: login)
        let pathDirectories =
            searchPath
            .split(separator: ":", omittingEmptySubsequences: true)
            .map(String.init)

        if let executable = resolveReference(settingsOverride, searchDirectories: knownDirectories + pathDirectories) {
            return await resolved(executable, source: .settingsOverride, loginPath: loginPath)
        }

        if let environmentOverride,
            let executable = resolveReference(
                environmentOverride, searchDirectories: knownDirectories + pathDirectories)
        {
            return await resolved(executable, source: .environmentOverride, loginPath: loginPath)
        }

        if let commandPath = login?.commandPath,
            let executable = resolveReference(commandPath, searchDirectories: pathDirectories)
        {
            return await resolved(executable, source: .loginShell, loginPath: loginPath)
        }

        for directory in knownDirectories {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent(executableName)
            if executableFileCheck(candidate.path) {
                return await resolved(candidate, source: .knownLocation, loginPath: loginPath)
            }
        }

        for directory in pathDirectories {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent(executableName)
            if executableFileCheck(candidate.path) {
                return await resolved(candidate, source: .path, loginPath: loginPath)
            }
        }

        return ProviderExecutableResolution(executable: nil, loginPath: loginPath)
    }

    private func resolveReference(_ rawValue: String, searchDirectories: [String]) -> URL? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let expanded = (value as NSString).expandingTildeInPath

        if expanded.contains("/") {
            let candidate = URL(fileURLWithPath: expanded).standardizedFileURL
            return executableFileCheck(candidate.path) ? candidate : nil
        }

        for directory in searchDirectories {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent(expanded)
                .standardizedFileURL
            if executableFileCheck(candidate.path) { return candidate }
        }
        return nil
    }

    private func resolved(
        _ url: URL,
        source: ExecutableResolutionSource,
        loginPath: String?
    ) async -> ProviderExecutableResolution {
        let executable = ResolvedExecutable(
            url: url.standardizedFileURL,
            version: await versionLookup(url),
            source: source
        )
        return ProviderExecutableResolution(executable: executable, loginPath: loginPath)
    }

    private func knownExecutableDirectories(login: LoginShellSnapshot?) -> [String] {
        let home = homeDirectory.path
        var directories = [
            "\(home)/.local/bin",
            "\(home)/.claude/local",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.npm/bin",
            "\(home)/.volta/bin",
            "\(home)/.bun/bin",
            "\(home)/Library/pnpm/bin",
            "\(home)/Library/pnpm",
            "\(home)/.local/share/pnpm",
            "\(home)/.local/share/fnm",
            "\(home)/Library/Application Support/fnm",
        ]

        if let prefix = environment["CODEX_INSTALL_DIR"]?.nilIfBlank {
            directories.insert(prefix, at: 0)
        }
        if let prefix = environment["NPM_CONFIG_PREFIX"]?.nilIfBlank {
            directories.insert(URL(fileURLWithPath: prefix).appendingPathComponent("bin").path, at: 0)
        }
        if let npmPrefix = login?.npmGlobalPrefix?.nilIfBlank {
            directories.insert(URL(fileURLWithPath: npmPrefix).appendingPathComponent("bin").path, at: 0)
        }
        if let pnpmBin = login?.pnpmGlobalBin?.nilIfBlank {
            directories.insert(pnpmBin, at: 0)
        }
        if let pnpmHome = environment["PNPM_HOME"]?.nilIfBlank {
            directories.insert(pnpmHome, at: 0)
        }
        if let voltaHome = environment["VOLTA_HOME"]?.nilIfBlank {
            directories.insert(URL(fileURLWithPath: voltaHome).appendingPathComponent("bin").path, at: 0)
        }
        if let bunInstall = environment["BUN_INSTALL"]?.nilIfBlank {
            directories.insert(URL(fileURLWithPath: bunInstall).appendingPathComponent("bin").path, at: 0)
        }

        if let nvmBin = environment["NVM_BIN"]?.nilIfBlank {
            directories.insert(nvmBin, at: 0)
        }
        if let fnmMultishell = environment["FNM_MULTISHELL_PATH"]?.nilIfBlank {
            directories.insert(URL(fileURLWithPath: fnmMultishell).appendingPathComponent("bin").path, at: 0)
        }

        let xdgDataHome = environment["XDG_DATA_HOME"]?.nilIfBlank ?? "\(home)/.local/share"
        directories.append(URL(fileURLWithPath: xdgDataHome).appendingPathComponent("pnpm").path)
        directories.append(URL(fileURLWithPath: xdgDataHome).appendingPathComponent("fnm").path)

        let nvmHome = environment["NVM_DIR"]?.nilIfBlank ?? "\(home)/.nvm"
        directories.append(
            contentsOf: versionManagerBinDirectories(
                root: URL(fileURLWithPath: nvmHome).appendingPathComponent("versions/node"),
                suffix: "bin"
            ))

        let fnmRoots = [
            URL(fileURLWithPath: "\(home)/.local/share/fnm"),
            URL(fileURLWithPath: "\(home)/Library/Application Support/fnm"),
            URL(fileURLWithPath: xdgDataHome).appendingPathComponent("fnm"),
            environment["FNM_DIR"]?.nilIfBlank.map(URL.init(fileURLWithPath:)),
        ].compactMap { $0 }
        for root in fnmRoots {
            directories.append(
                contentsOf: versionManagerBinDirectories(
                    root: root.appendingPathComponent("node-versions"),
                    suffix: "installation/bin"
                ))
        }

        return uniqueExistingDirectories(directories)
    }

    private func versionManagerBinDirectories(root: URL, suffix: String) -> [String] {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        return
            entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
            .map { $0.appendingPathComponent(suffix).path }
    }

    private func uniqueExistingDirectories(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.compactMap { path in
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
            guard seen.insert(normalized).inserted,
                FileManager.default.fileExists(atPath: normalized)
            else { return nil }
            return normalized
        }
    }

    private static func readVersion(_ url: URL) async -> String? {
        let process = ProcessOutputRunner(
            executableURL: url,
            arguments: ["--version"],
            environment: ProcessInfo.processInfo.environment,
            timeout: 1.5
        )
        guard let result = await Task.detached(priority: .utility, operation: { process.run() }).value,
            result.status == 0
        else { return nil }
        let output = String(decoding: result.stdout + result.stderr, as: UTF8.self)
        return
            output
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfBlank
    }
}

private enum LoginShellLookup {
    static func snapshot(_ command: String) async -> LoginShellSnapshot? {
        guard command.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-".contains($0)) }) else {
            return nil
        }

        let script = [
            "printf '%s\\n' '__MCVECTOR_PATH_START__'; printf '%s' \"$PATH\"; printf '%s\\n' '__MCVECTOR_PATH_END__'",
            "printf '%s\\n' '__MCVECTOR_COMMAND_START__'; command -v \(command) 2>/dev/null || true; printf '%s\\n' '__MCVECTOR_COMMAND_END__'",
            "printf '%s\\n' '__MCVECTOR_NPM_PREFIX_START__'; npm prefix -g 2>/dev/null || true; printf '%s\\n' '__MCVECTOR_NPM_PREFIX_END__'",
            "printf '%s\\n' '__MCVECTOR_PNPM_BIN_START__'; pnpm bin -g 2>/dev/null || true; printf '%s\\n' '__MCVECTOR_PNPM_BIN_END__'",
        ].joined(separator: "; ")
        let runner = ProcessOutputRunner(
            executableURL: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lc", script],
            environment: ProcessInfo.processInfo.environment,
            timeout: 3
        )
        guard let result = await Task.detached(priority: .utility, operation: { runner.run() }).value,
            result.status == 0
        else { return nil }
        let output = String(decoding: result.stdout, as: UTF8.self)
        return LoginShellSnapshot(
            path: capture(output, between: "__MCVECTOR_PATH_START__", and: "__MCVECTOR_PATH_END__") ?? "",
            commandPath: capture(output, between: "__MCVECTOR_COMMAND_START__", and: "__MCVECTOR_COMMAND_END__")?
                .nilIfBlank,
            npmGlobalPrefix: capture(
                output, between: "__MCVECTOR_NPM_PREFIX_START__", and: "__MCVECTOR_NPM_PREFIX_END__")?.nilIfBlank,
            pnpmGlobalBin: capture(output, between: "__MCVECTOR_PNPM_BIN_START__", and: "__MCVECTOR_PNPM_BIN_END__")?
                .nilIfBlank
        )
    }

    private static func capture(_ output: String, between start: String, and end: String) -> String? {
        guard let startRange = output.range(of: start),
            let endRange = output.range(of: end, range: startRange.upperBound..<output.endIndex)
        else { return nil }
        return String(output[startRange.upperBound..<endRange.lowerBound])
            .trimmingCharacters(in: .newlines)
    }
}

private final class ExecutableFileCache: @unchecked Sendable {
    static let shared = ExecutableFileCache()

    private let cache = NSCache<NSString, NSNumber>()

    func isExecutableFile(atPath path: String) -> Bool {
        let key = URL(fileURLWithPath: path).standardizedFileURL.path as NSString
        if let cached = cache.object(forKey: key) { return cached.boolValue }
        let result = FileManager.default.isExecutableFile(atPath: key as String)
        cache.setObject(NSNumber(value: result), forKey: key)
        return result
    }
}

private struct ProcessOutput: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: Data
}

/// Runs short, bounded subprocesses off the main actor and drains both pipes while they run.
private final class ProcessOutputRunner: @unchecked Sendable {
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

    func run() -> ProcessOutput? {
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = stdout
        process.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if !data.isEmpty { self?.append(data, to: .stdout) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if !data.isEmpty { self?.append(data, to: .stderr) }
        }

        let timeoutTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timeoutTimer.schedule(deadline: .now() + timeout)
        timeoutTimer.setEventHandler { [weak self] in
            guard let self, self.process.isRunning else { return }
            self.outputLock.lock()
            self.timedOut = true
            self.outputLock.unlock()
            self.process.terminate()
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        timeoutTimer.resume()
        process.waitUntilExit()
        timeoutTimer.cancel()
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        append(stdout.fileHandleForReading.readDataToEndOfFile(), to: .stdout)
        append(stderr.fileHandleForReading.readDataToEndOfFile(), to: .stderr)

        outputLock.lock()
        let output = ProcessOutput(status: process.terminationStatus, stdout: stdoutData, stderr: stderrData)
        let didTimeOut = timedOut
        outputLock.unlock()
        return didTimeOut ? nil : output
    }

    private func append(_ data: Data, to stream: Stream) {
        outputLock.lock()
        switch stream {
        case .stdout: stdoutData.append(data)
        case .stderr: stderrData.append(data)
        }
        outputLock.unlock()
    }
}

extension String {
    fileprivate var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
