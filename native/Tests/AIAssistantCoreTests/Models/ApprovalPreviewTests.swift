// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): Test Core approval preview decoding, structured values, and safe paths without lab fixtures. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

struct ApprovalPreviewTests {
    @Test func pluginPreviewDecodesFromSerializedJSON() throws {
        let json: JSONValue = .object([
            "kind": .string("plugin"), "action": .string("install"),
            "name": .string("EssentialsX"), "version": .string("2.21.0"),
            "source": .string("Modrinth"),
            "projectURL": .string("https://modrinth.com/plugin/essentialsx"),
            "downloadURL": .string("https://cdn.modrinth.com/EssentialsX-2.21.0.jar"),
            "destination": .string("plugins/EssentialsX-2.21.0.jar"),
            "gameVersions": .array([.string("1.21.1")]),
            "description": .string("Homes, warps, and server commands."),
            "iconURL": .string("https://modrinth.com/plugin/essentialsx"),
            "downloads": .int(14_800_000), "dependencies": .array([]),
        ])
        let data = try JSONSerialization.data(withJSONObject: json.foundationObject)
        let object = try JSONSerialization.jsonObject(with: data)
        let decoded = JSONValue(foundation: object)
        #expect(decoded == json)
        guard case .plugin(let plugin)? = ApprovalPreview(json: decoded) else {
            Issue.record("Expected a plugin preview")
            return
        }
        #expect(plugin.name == "EssentialsX")
        #expect(plugin.version == "2.21.0")
        #expect(plugin.source == "Modrinth")
        #expect(plugin.destination == "plugins/EssentialsX-2.21.0.jar")
        #expect(plugin.gameVersions == ["1.21.1"])
        #expect(plugin.downloads == 14_800_000)
        #expect(plugin.dependencies.isEmpty)
        #expect(plugin.versions.isEmpty)
    }

    @Test func pluginPreviewIncludesSelectableCompatibleVersions() {
        let json: JSONValue = .object([
            "kind": .string("plugin"), "action": .string("install"),
            "name": .string("EssentialsX"), "version": .string("2.22.0"),
            "source": .string("Modrinth"), "projectURL": .string("https://modrinth.com/plugin/essentialsx"),
            "downloadURL": .string("https://modrinth.com/plugin/essentialsx"), "destination": .string("plugins"),
            "gameVersions": .array([.string("1.21.4")]), "description": .string("Homes."),
            "iconURL": .string("https://example.test/icon.png"), "downloads": .int(5), "dependencies": .array([]),
            "versions": .array([
                .object([
                    "id": .string("version-id"), "name": .string("2.22.0"),
                    "gameVersions": .array([.string("1.21.4")]), "loaders": .array([.string("paper")]),
                    "published": .string("2026-12-01"), "compatible": .bool(true),
                ])
            ]),
            "selectedVersionID": .string("version-id"),
            "offersBackupFirst": .bool(true), "danger": .bool(true),
        ])
        guard case .plugin(let plugin)? = ApprovalPreview(json: json) else {
            Issue.record("Expected a plugin preview")
            return
        }
        #expect(plugin.selectedVersionID == "version-id")
        #expect(
            plugin.versions == [
                PreviewPluginVersion(
                    id: "version-id", name: "2.22.0", gameVersions: ["1.21.4"], loaders: ["paper"],
                    published: "2026-12-01", compatible: true
                )
            ])
        #expect(plugin.offersBackupFirst)
        #expect(plugin.danger)
        #expect(ApprovalPreview.plugin(plugin).offersBackupFirst)
        #expect(ApprovalPreview.plugin(plugin).danger)
        #expect(ApprovalPreview(json: ApprovalPreview.plugin(plugin).json) == .plugin(plugin))
    }

    @Test func serverCreationPreviewDecodesAndRejectsBadValues() {
        let json: JSONValue = .object([
            "kind": .string("serverCreation"), "name": .string("survival"), "software": .string("Paper"),
            "version": .string("1.21.4"), "memoryMB": .int(4096), "port": .int(25565),
        ])
        #expect(
            ApprovalPreview(json: json)
                == .serverCreation(
                    PreviewServerCreation(
                        name: "survival", software: "Paper", version: "1.21.4", memoryMB: 4096, port: 25565
                    )))
        var badPort = json.object ?? [:]
        badPort["port"] = .int(70000)
        #expect(ApprovalPreview(json: .object(badPort)) == nil)
        var noName = json.object ?? [:]
        noName["name"] = .string("")
        #expect(ApprovalPreview(json: .object(noName)) == nil)
    }

    @Test func missingServerPropertiesPathDefaultsInPreviewDecoder() {
        let json: JSONValue = .object([
            "kind": .string("fileChange"), "before": .string("old"), "after": .string("new"),
        ])
        guard case .fileChange(let change)? = ApprovalPreview(json: json) else {
            Issue.record("Expected a file preview")
            return
        }
        #expect(change.path == "server.properties")
        #expect(change.before == "old")
        #expect(change.after == "new")
    }

    @Test func decodesStructuredChangesFilesAndVersionPreviews() {
        let changesJSON: JSONValue = .object([
            "kind": .string("changes"), "title": .string("Server settings"),
            "rows": .array([
                .object([
                    "label": .string("memory_mb"), "before": .string("2048"), "after": .string("4096"),
                ])
            ]),
            "offersBackupFirst": .bool(true), "danger": .bool(false),
        ])
        let filesJSON: JSONValue = .object([
            "kind": .string("files"), "title": .string("Move files"),
            "entries": .array([
                .object([
                    "path": .string("plugins/example.jar"), "isDirectory": .bool(false), "bytes": .int(24),
                ])
            ]),
            "totalBytes": .int(24), "offersBackupFirst": .bool(true), "danger": .bool(true),
        ])
        let versionJSON: JSONValue = .object([
            "kind": .string("versionChange"), "softwareBefore": .string("Paper"),
            "softwareAfter": .string("Paper"), "versionBefore": .string("1.21.4"),
            "versionAfter": .string("1.22"), "requiredJava": .string("Java 25"),
            "warnings": .array([.string("Check plugin compatibility.")]),
            "offersBackupFirst": .bool(true), "danger": .bool(true),
        ])

        guard case .changes(let changes)? = ApprovalPreview(json: changesJSON),
            case .files(let files)? = ApprovalPreview(json: filesJSON),
            case .versionChange(let version)? = ApprovalPreview(json: versionJSON)
        else {
            Issue.record("Expected typed management previews")
            return
        }
        #expect(changes.rows == [PreviewChangeRow(label: "memory_mb", before: "2048", after: "4096")])
        #expect(changes.offersBackupFirst)
        #expect(!changes.danger)
        #expect(files.entries == [PreviewFileEntry(path: "plugins/example.jar", isDirectory: false, bytes: 24)])
        #expect(files.totalBytes == 24)
        #expect(files.danger)
        #expect(version.requiredJava == "Java 25")
        #expect(version.warnings == ["Check plugin compatibility."])
        #expect(version.offersBackupFirst && version.danger)
        #expect(ApprovalPreview.files(files).json == filesJSON)
        #expect(ApprovalPreview.versionChange(version).json == versionJSON)
    }

    @Test func structuredFilePreviewRejectsPathTraversal() {
        let json: JSONValue = .object([
            "kind": .string("files"), "title": .string("Move files"),
            "entries": .array([.object(["path": .string("../secrets"), "isDirectory": .bool(false)])]),
            "totalBytes": .int(0),
        ])
        #expect(ApprovalPreview(json: json) == nil)
    }
}
