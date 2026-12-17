// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import CryptoKit
    import Foundation

    extension LiveToolVerifier {
        static func require(_ condition: Bool, _ reason: String) -> Effect {
            condition ? .pass : .fail(reason)
        }

        static func hasNewLine(_ text: String, before: Snapshot, after: Snapshot) -> Bool {
            after.console.contains { id, line in before.console[id] == nil && line.contains(text) }
        }

        static func moved(_ source: String, to destination: String, before: Snapshot, after: Snapshot) -> Effect {
            require(
                before.fileStates[source] == .typeRegular && before.fileStates[destination] == nil
                    && after.fileStates[source] == nil && after.fileStates[destination] == .typeRegular,
                "\(source) did not move to \(destination)")
        }

        static func changedValue(
            _ key: String, separator: Character, to target: String, before: String?, after: String?
        ) -> Effect {
            require(
                value(key, separator: separator, in: before) != target
                    && value(key, separator: separator, in: after) == target,
                "\(key) did not change to \(target) on disk")
        }

        static func value(_ key: String, separator: Character, in text: String?) -> String? {
            text?.split(whereSeparator: \.isNewline).compactMap { line -> String? in
                let pair = line.split(separator: separator, maxSplits: 1, omittingEmptySubsequences: false)
                guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces) == key else { return nil }
                return pair[1].trimmingCharacters(in: .whitespaces)
            }.last
        }

        static func luckPerms(_ state: Snapshot) -> [String: Artifact] {
            state.plugins.filter { $0.key.localizedCaseInsensitiveContains("LuckPerms") }
        }

        static func json(_ text: String) -> Any? {
            try? JSONSerialization.jsonObject(with: Data(text.utf8))
        }

        static func jsonArray(_ text: String) -> [[String: Any]] {
            json(text) as? [[String: Any]] ?? []
        }

        static func property(_ key: String, in text: String) -> String? {
            string(key, in: text) ?? value(key, separator: "=", in: text)
        }

        static func string(_ key: String, in text: String) -> String? {
            find(key, in: json(text)) as? String
        }

        static func integer(_ key: String, in text: String) -> Int? {
            find(key, in: json(text)) as? Int
        }

        static func bool(_ key: String, in text: String) -> Bool? {
            find(key, in: json(text)) as? Bool
        }

        static func array(_ key: String, in text: String) -> [[String: Any]]? {
            find(key, in: json(text)) as? [[String: Any]]
        }

        static func find(_ key: String, in value: Any?) -> Any? {
            if let object = value as? [String: Any] {
                if let found = object[key] { return found }
                for child in object.values {
                    if let found = find(key, in: child) { return found }
                }
            } else if let values = value as? [Any] {
                for child in values {
                    if let found = find(key, in: child) { return found }
                }
            }
            return nil
        }

        static func objects(_ text: String) -> [[String: Any]] {
            func collect(_ value: Any?) -> [[String: Any]] {
                if let object = value as? [String: Any] {
                    return [object] + object.values.flatMap(collect)
                }
                if let values = value as? [Any] { return values.flatMap(collect) }
                return []
            }
            return collect(json(text))
        }

        static func contains(_ needle: String, in text: String) -> Bool {
            text.localizedCaseInsensitiveContains(needle)
        }

        static func newer(_ candidate: String, than current: String) -> Bool {
            func components(_ version: String) -> [Int] {
                version.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            }
            let lhs = components(candidate)
            let rhs = components(current)
            guard !lhs.isEmpty, !rhs.isEmpty else { return candidate != current }
            for index in 0..<max(lhs.count, rhs.count) {
                let candidatePart = index < lhs.count ? lhs[index] : 0
                let currentPart = index < rhs.count ? rhs[index] : 0
                if candidatePart != currentPart { return candidatePart > currentPart }
            }
            return false
        }

        static func candidateVersions(in output: String) -> Set<String> {
            let versions = objects(output).compactMap { candidate in
                (candidate["version"] ?? candidate["targetVersion"] ?? candidate["target_version"]) as? String
            }
            return Set(versions)
        }

        static func text(_ url: URL) -> String? {
            try? String(contentsOf: url, encoding: .utf8)
        }

        static func fileType(_ url: URL) -> FileAttributeType? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        }

        static func children(_ url: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }

        static func backupArchives(in dataDirectory: URL) -> Set<String> {
            let directory = dataDirectory.appending(path: "backups/server-1", directoryHint: .isDirectory)
            let catalog =
                text(directory.appending(path: ".mc-vector-backup-catalog.json")).flatMap(json)
                as? [String: Any]
            guard catalog?["serverId"] as? String == "server-1",
                let records = catalog?["records"] as? [[String: Any]]
            else { return [] }
            let archiveNames = Set(
                records.compactMap { record -> String? in
                    guard record["restoreEligible"] as? Bool == true else { return nil }
                    return record["archivePath"] as? String
                })
            return Set(
                children(directory).compactMap { archive in
                    let name = archive.lastPathComponent
                    return archiveNames.contains(name) && isZIP(archive) ? name : nil
                })
        }

        static func isZIP(_ url: URL) -> Bool {
            guard fileType(url) == .typeRegular, let file = try? FileHandle(forReadingFrom: url) else { return false }
            defer { try? file.close() }
            return (try? file.read(upToCount: 4)) == Data([0x50, 0x4b, 0x03, 0x04])
        }

        static func fingerprint(_ url: URL) -> Artifact? {
            guard fileType(url) == .typeRegular, let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            do {
                var hash = SHA256()
                let header = try file.read(upToCount: 4) ?? Data()
                hash.update(data: header)
                while let block = try file.read(upToCount: 1_048_576), !block.isEmpty {
                    hash.update(data: block)
                }
                return Artifact(hash: hash.finalize(), isZIP: header == Data([0x50, 0x4b, 0x03, 0x04]))
            } catch {
                return nil
            }
        }
    }
#endif
