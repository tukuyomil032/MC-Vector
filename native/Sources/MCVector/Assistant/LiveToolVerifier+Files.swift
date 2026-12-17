// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation

    extension LiveToolVerifier {
        static func filesEffect(tool: String, context: EffectContext) -> Effect {
            let stepID = context.stepID
            let output = context.output
            let before = context.before
            let after = context.after
            switch tool {
            case "list_files":
                return require(
                    objects(output).contains { $0["name"] as? String == "server.properties" },
                    "root listing omitted server.properties")
            case "create_file_entry":
                let createsDirectory = stepID == "create-live-directory"
                let path = createsDirectory ? "live" : "live/note.txt"
                let type: FileAttributeType = createsDirectory ? .typeDirectory : .typeRegular
                return require(
                    before.fileStates[path] == nil && after.fileStates[path] == type, "\(path) was not created")
            case "rename_file":
                return moved("live/note.txt", to: "live/memo.txt", before: before, after: after)
            case "move_files":
                return moved("live/memo.txt", to: "config/memo.txt", before: before, after: after)
            case "trash_files":
                // The production tool uses FileManager.trashItem. Its destination is outside the fixture.
                return require(
                    before.fileStates["config/memo.txt"] == .typeRegular && after.fileStates["config/memo.txt"] == nil,
                    "config/memo.txt did not disappear from the fixture")
            default:
                return .notApplicable
            }
        }
    }
#endif
