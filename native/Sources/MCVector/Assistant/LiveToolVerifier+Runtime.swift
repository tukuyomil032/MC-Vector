// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func runtimeEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "get_server_status":
                guard ["online", "offline"].contains(before.runtimeStatus ?? "") else {
                    return .fail("no settled server status")
                }
                let status = before.runtimeStatus == "online" ? "running" : "stopped"
                return require(
                    output.contains("The server is \(status).")
                        || bool("running", in: output) == (status == "running"),
                    "expected running=\(status == "running"); found "
                        + "\(bool("running", in: output).map { String($0) } ?? "missing")")
            case "start_server":
                return require(
                    before.runtimeStatus == "offline" && after.runtimeStatus == "online"
                        && hasNewLine(startupMessage, before: before, after: after),
                    "server did not go online with a new startup line")
            case "stop_server":
                return require(
                    before.runtimeStatus == "online" && after.runtimeStatus == "offline",
                    "server did not go from online to offline")
            case "restart_server":
                return require(
                    before.runtimeStatus == "online" && after.runtimeStatus == "online"
                        && hasNewLine(startupMessage, before: before, after: after),
                    "running server produced no new startup line")
            case "send_command":
                return require(
                    hasNewLine(listMessage, before: before, after: after),
                    "new console response to list did not appear")
            case "read_recent_logs":
                return require(
                    before.console.values.contains { $0.contains(startupMessage) }
                        && contains(startupMessage, in: output),
                    "tool output omitted the fixture's startup console line")
            default:
                return .notApplicable
            }
        }
    }
#endif
