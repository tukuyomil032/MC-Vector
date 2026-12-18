// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func playersEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "list_players":
                return require(
                    playerListFiles.keys.allSatisfy { key in
                        guard let entries = array(key, in: output) else { return false }
                        let names = entries.compactMap { ($0["name"] ?? $0["ip"]) as? String }
                        return entries.count == names.count && names.sorted() == before.playerLists[key]?.sorted()
                    }, "tool output did not match the fixture's player lists")
            case "update_player_list":
                return require(
                    before.playerLists["whitelist"]?.contains("LiveTester") == false
                        && after.playerLists["whitelist"]?.contains("LiveTester") == true,
                    "LiveTester was not added to whitelist.json")
            default:
                return .notApplicable
            }
        }
    }
#endif
