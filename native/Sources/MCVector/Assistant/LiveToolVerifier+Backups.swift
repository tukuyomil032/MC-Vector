// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    extension LiveToolVerifier {
        static func backupsEffect(tool: String, context: EffectContext) -> Effect {
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "create_backup":
                let added = after.backups.subtracting(before.backups)
                return require(
                    added.contains(backupName),
                    "\(backupName) was not created and cataloged in backups/server-1")
            case "list_backups":
                return require(
                    before.backups.contains(backupName)
                        && objects(output).contains { $0["name"] as? String == backupName },
                    "tool output omitted \(backupName) from the fixture")
            case "restore_backup":
                return require(
                    before.eula == fixtureEula + restoreMarker && after.eula == fixtureEula,
                    "eula.txt did not return to its archived fixture bytes")
            default:
                return .notApplicable
            }
        }
    }
#endif
