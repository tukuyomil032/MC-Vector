// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func pluginsEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "search_plugins":
                let hasName = contains("LuckPerms", in: output)
                let hasDownloadCount = contains("downloads", in: output) || contains("download", in: output)
                let hasProject = hasName && hasDownloadCount
                return require(hasProject, "tool output did not contain a LuckPerms project record")
            case "list_plugin_versions":
                return require(
                    objects(output).contains {
                        $0["compatible"] as? Bool == true && ($0["id"] as? String)?.isEmpty == false
                            && ($0["name"] as? String)?.isEmpty == false
                    }, "tool output did not contain a compatible plugin version")
            case "install_plugin":
                return require(
                    luckPerms(before).isEmpty
                        && luckPerms(after).contains { $0.key.hasSuffix(".jar") && $0.value.isZIP },
                    "an enabled LuckPerms JAR did not appear")
            case "list_plugins":
                return require(
                    before.plugins["Essentials.jar"] != nil && output.contains("Essentials.jar"),
                    "tool output omitted the installed Essentials.jar")
            case "update_plugins":
                let old = Set(luckPerms(before).values.map(\.hash))
                let updated = luckPerms(after).values.filter(\.isZIP).map(\.hash)
                return require(
                    !old.isEmpty && !updated.isEmpty && old.isDisjoint(with: updated),
                    "installed LuckPerms JAR bytes were not replaced")
            case "toggle_plugin":
                return require(
                    luckPerms(before).contains { name, artifact in
                        name.hasSuffix(".jar") && after.plugins[name] == nil
                            && after.plugins[name + ".disabled"] == artifact
                    }, "enabled LuckPerms JAR did not become the matching .jar.disabled file")
            case "remove_plugin":
                return require(
                    !luckPerms(before).isEmpty && luckPerms(after).isEmpty,
                    "installed LuckPerms JAR still present or missing before removal")
            default:
                return .notApplicable
            }
        }
    }
#endif
