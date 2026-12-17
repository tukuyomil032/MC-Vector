// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func settingsEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "get_server_properties":
                guard let motd = value("motd", separator: "=", in: before.properties) else {
                    return .fail("missing fixture motd")
                }
                return require(
                    property("motd", in: output) == motd,
                    "expected motd=\(motd); found \(property("motd", in: output) ?? "missing")")
            case "update_server_properties":
                return changedValue(
                    "motd", separator: "=", to: "LiveTools", before: before.properties, after: after.properties)
            case "read_config_file":
                guard let viewDistance = value("view-distance", separator: ":", in: before.config) else {
                    return .fail("missing fixture view-distance")
                }
                // The structured result carries the file as one JSON string; read its lines.
                let text = string("content", in: output) ?? output
                return require(
                    value("view-distance", separator: ":", in: text) == viewDistance,
                    "tool output did not show fixture view-distance")
            case "write_config_file":
                return changedValue(
                    "view-distance", separator: ":", to: "12", before: before.config, after: after.config)
            case "get_server_settings":
                let memory = integer("memoryMb", in: output)
                let port = integer("port", in: output)
                return require(
                    before.fixture != nil && memory == before.fixture?.memory && port == before.fixture?.port,
                    "expected memoryMb=\(before.fixture?.memory ?? -1), port=\(before.fixture?.port ?? -1); "
                        + "found memoryMb=\(memory.map(String.init) ?? "missing"), "
                        + "port=\(port.map(String.init) ?? "missing")")
            case "update_server_settings":
                return require(
                    before.fixture != nil && before.fixture?.memory != 3072 && after.fixture?.memory == 3072,
                    "expected server-1 memory=3072 MiB; found "
                        + "\(after.fixture?.memory.description ?? "missing") MiB in app registry")
            default:
                return .notApplicable
            }
        }
    }
#endif
