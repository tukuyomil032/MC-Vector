// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// The real Rust core, started once per test process on a data folder of its
/// own (MCVECTOR_DATA_DIR, honored by debug builds), with the servers the E2E
/// fixture has (scripts/fixtures/e2e, scripts/lib/fixture.sh).
///
/// Tests that change files work in a folder of their own inside a server
/// (`TestCore.workspace`), so they can run side by side.
enum TestCore {
    /// The registered fixture servers.
    static let serverID = "server-1"
    static let secondServerID = "server-2"
    /// EULA not accepted (eula=false), for the start gates.
    static let noEulaServerID = "server-3"

    struct StartFailure: Error, CustomStringConvertible {
        let description: String
    }

    /// The data folder, after the core has started on it.
    static func dataDirectory() throws -> URL {
        switch started {
        case .success(let url): return url
        case .failure(let error): throw error
        }
    }

    /// A server's folder.
    static func serverDirectory(_ id: String = serverID) throws -> URL {
        try dataDirectory().appendingPathComponent("servers/\(id)", isDirectory: true)
    }

    /// A new folder inside a server, and its path from the server root.
    static func workspace(_ name: String, server: String = serverID) throws -> (url: URL, relative: String) {
        let relative = "test-\(name)-\(UUID().uuidString.prefix(8))"
        let url = try serverDirectory(server).appendingPathComponent(relative, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return (url, relative)
    }

    private static let started: Result<URL, StartFailure> = {
        do {
            let directory = try TestDirectory.make("core")
            try writeFixture(in: directory)
            setenv("MCVECTOR_DATA_DIR", directory.path, 1)
            switch try CoreClient.start(bundlePath: TestDirectory.nativeDirectory.path) {
            case .ready:
                return .success(directory)
            case .heldByOther(let owner):
                return .failure(StartFailure(description: "data lock held by \(String(describing: owner))"))
            }
        } catch {
            return .failure(StartFailure(description: "core did not start: \(error)"))
        }
    }()

    /// servers.json and each server's folder, as prepare_fixture writes them.
    private static func writeFixture(in directory: URL) throws {
        let servers = [
            (id: serverID, name: "Test Server", software: "Paper", version: "1.21.10", port: 25565),
            (id: secondServerID, name: "Second Server", software: "Vanilla", version: "1.20.4", port: 25566),
            (id: noEulaServerID, name: "No EULA Server", software: "Paper", version: "1.21.10", port: 25567),
        ]
        let entries = servers.map { server in
            """
              {
                "id": "\(server.id)",
                "name": "\(server.name)",
                "version": "\(server.version)",
                "software": "\(server.software)",
                "port": \(server.port),
                "memory": 2048,
                "path": "\(directory.path)/servers/\(server.id)",
                "status": "offline",
                "createdDate": "2026-01-01T00:00:00.000Z"
              }
            """
        }
        try TestDirectory.write("[\n\(entries.joined(separator: ",\n"))\n]\n", to: "servers.json", in: directory)
        try TestDirectory.write("{\"locale\":\"en\"}\n", to: "config.json", in: directory)
        for server in servers {
            let tree = directory.appendingPathComponent("servers/\(server.id)", isDirectory: true)
            try TestDirectory.write(
                "motd=\(server.id)\nserver-port=\(server.port)\n", to: "server.properties", in: tree)
            try TestDirectory.write(
                server.id == noEulaServerID ? "eula=false\n" : "eula=true\n", to: "eula.txt", in: tree)
            try TestDirectory.write("stand-in jar\n", to: "server.jar", in: tree)
            try TestDirectory.write(
                "settings:\n  timings: true\n  view-distance: 10\n", to: "config/paper.yml", in: tree)
            try TestDirectory.write("fake plugin\n", to: "plugins/Essentials.jar", in: tree)
            try TestDirectory.write("newbies:\n  kit: tools\n", to: "plugins/Essentials/config.yml", in: tree)
            try TestDirectory.write(
                "[12:00:00 INFO]: Starting minecraft server\n", to: "logs/latest.log", in: tree)
            try FileManager.default.createDirectory(
                at: tree.appendingPathComponent("empty"), withIntermediateDirectories: true)
            try TestDirectory.write("[]\n", to: "ops.json", in: tree)
            try TestDirectory.write("[]\n", to: "whitelist.json", in: tree)
            try TestDirectory.write("[]\n", to: "banned-players.json", in: tree)
            try TestDirectory.write("[]\n", to: "banned-ips.json", in: tree)
        }
    }
}
