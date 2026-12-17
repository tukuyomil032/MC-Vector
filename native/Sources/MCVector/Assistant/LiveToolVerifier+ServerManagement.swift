// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func serverManagementEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            let availableVersions = context.availableVersions
            switch tool {
            case "list_server_versions":
                return serverVersionsEffect(output: output, before: before)
            case "create_server":
                guard let created = after.created else { return .fail("LiveToolsServer is missing from app registry") }
                return require(
                    before.registry != nil && before.created == nil && created.version == "1.21.10"
                        && created.software == "Paper" && created.port == 25631
                        && after.installedServers[created.path]?.isZIP == true,
                    "new registry entry or installed server.jar did not match LiveToolsServer")
            case "clone_server":
                guard let clone = after.clone, let fixture = before.fixture,
                    let source = before.installedServers[fixture.path]
                else { return .fail("missing registered clone or source JAR") }
                return require(
                    before.clone == nil && clone.id != fixture.id && clone.path != fixture.path
                        && clone.version == fixture.version && after.installedServers[clone.path] == source,
                    "registered clone did not have its own copy of the fixture server.jar")
            case "delete_server":
                guard let clone = before.clone else { return .fail("LiveToolsClone was missing before deletion") }
                return require(
                    before.serverDirectories.contains(clone.path) && after.registry != nil && after.clone == nil
                        && after.registry?.contains { $0.id == clone.id } == false
                        && !after.serverDirectories.contains(clone.path) && after.fixture != nil,
                    "clone registry entry or managed directory remained after deletion")
            case "upgrade_server":
                guard let fixture = after.fixture, let old = before.installedServers[fixture.path],
                    let new = after.installedServers[fixture.path]
                else { return .fail("missing registered fixture or server.jar") }
                let availableVersionText =
                    availableVersions.isEmpty
                    ? "the available candidates"
                    : availableVersions.sorted().joined(separator: ", ")
                return require(
                    before.fixture?.version != fixture.version && fixture.software == "Paper"
                        && newer(fixture.version, than: before.fixture?.version ?? "")
                        && (availableVersions.isEmpty || availableVersions.contains(fixture.version))
                        && new.isZIP && old.hash != new.hash,
                    "expected a newer registered Paper version from "
                        + "\(availableVersionText) "
                        + "and changed ZIP server.jar; found version=\(fixture.version), "
                        + "zip=\(new.isZIP), "
                        + "jarChanged=\(old.hash != new.hash)")
            default:
                return .notApplicable
            }
        }

        static func serverVersionsEffect(output: String, before: Snapshot) -> Effect {
            let candidates = objects(output)
            let currentVersion = string("currentVersion", in: output) ?? string("current_version", in: output)
            return require(
                before.fixture != nil && currentVersion == before.fixture?.version
                    && candidates.contains { candidate in
                        guard let version = candidate["version"] as? String else { return false }
                        return newer(version, than: before.fixture?.version ?? "")
                    },
                "expected currentVersion=\(before.fixture?.version ?? "missing") and a newer candidate; "
                    + "found currentVersion=\(currentVersion ?? "missing"), "
                    + "candidates=\(candidates.compactMap { $0["version"] as? String })")
        }
    }
#endif
