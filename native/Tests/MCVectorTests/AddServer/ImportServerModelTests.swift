// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// ImportServerModel against the real core. Folders are made in the test run
/// folder, and every server an import makes is deleted again. Imports copy
/// local files only, so nothing reaches the network. Serialized.
@Suite("ImportServerModel", .serialized)
@MainActor
struct ImportServerModelTests {
    /// A folder that looks like a Paper server: a jar named for its software and
    /// version, server.properties with a port, an accepted EULA, and a world.
    private func paperFolder() throws -> URL {
        let folder = try TestDirectory.make("import")
        try TestDirectory.write("jar\n", to: "paper-1.21.10-123.jar", in: folder)
        try TestDirectory.write("server-port=25577\nmotd=imported\n", to: "server.properties", in: folder)
        try TestDirectory.write("eula=true\n", to: "eula.txt", in: folder)
        try TestDirectory.write("level\n", to: "world/level.dat", in: folder)
        try TestDirectory.write("plugin\n", to: "plugins/Essentials.jar", in: folder)
        return folder
    }

    /// A folder whose jar names no known software and that has no properties.
    private func unknownFolder() throws -> URL {
        let folder = try TestDirectory.make("unknown")
        try TestDirectory.write("jar\n", to: "server.jar", in: folder)
        return folder
    }

    private func serverExists(named name: String) async throws -> Bool {
        let servers = try await CoreClient.servers()
        return servers.contains { $0.name == name }
    }

    private func deleteServer(_ id: String) async {
        _ = try? await CoreClient.deleteServer(id: id)
    }

    /// The error the core gives when an import token is used after it was dropped.
    private func tokenError(_ token: String) async -> CoreError? {
        let input = NewServerInput(
            operationId: UUID().uuidString.lowercased(), name: "expired-\(UUID().uuidString.prefix(8))",
            profileName: nil, groupName: nil, software: "Paper", version: "", port: 25599, memoryGb: 1,
            templateId: nil, importToken: token)
        do {
            _ = try await CoreClient.createServer(input) { _ in }
            return nil
        } catch {
            return error
        }
    }

    // MARK: Form defaults

    @Test func aNewImportHasNoFolderAndIsNotValid() {
        let model = ImportServerModel()
        #expect(model.phase == .choosing)
        #expect(model.analysis == nil)
        #expect(!model.isValid)
        #expect(!model.softwareWasDetected)
        #expect(!model.showsNoJar)
        #expect(model.failure == nil)
        #expect(model.software == CreateServerModel.defaultSoftware)
        #expect(model.version.isEmpty)
        #expect(model.portText == ServerNumbers.defaultPort)
        #expect(model.memoryText == ServerNumbers.defaultMemory)
        #expect(model.softwareOptions.contains(where: { $0.name == "Paper" }))
    }

    @Test func discardingWithNothingPickedChangesNothing() async {
        let model = ImportServerModel()
        model.discard()
        #expect(model.phase == .choosing)
        #expect(model.analysis == nil)
        let created = await model.importServer()
        #expect(created == nil)
        #expect(model.phase == .choosing)
    }

    // MARK: Name

    @Test(arguments: ["", "   "])
    func aBlankNameIsRequired(name: String) {
        let model = ImportServerModel()
        model.name = name
        #expect(model.nameError == L10n.t("addServer.name.required"))
    }

    @Test(arguments: ["My Server 2", "server.v2", "サーバー", "a_b-c"])
    func anImportedNameMayHaveSpacesDotsAndJapanese(name: String) {
        let model = ImportServerModel()
        model.name = name
        #expect(model.nameError == nil)
    }

    @Test(arguments: ["a/b", "a\\b", "a:b", "a\u{7}b", "tab\tname"])
    func aNameWithSeparatorsColonsOrControlCharactersIsRefused(name: String) {
        let model = ImportServerModel()
        model.name = name
        #expect(model.nameError == L10n.t("native.import.nameInvalid"))
    }

    @Test func theNameLimitIsCountedInBytes() {
        let model = ImportServerModel()
        model.name = String(repeating: "a", count: 128)
        #expect(model.nameError == nil)
        model.name = String(repeating: "a", count: 129)
        #expect(model.nameError == L10n.t("native.import.nameInvalid"))

        // Each of these is 3 bytes: 42 of them are 126 bytes, 43 are 129.
        model.name = String(repeating: "あ", count: 42)
        #expect(model.nameError == nil)
        model.name = String(repeating: "あ", count: 43)
        #expect(model.nameError == L10n.t("native.import.nameInvalid"))
    }

    // MARK: Picking a folder

    @Test func aFolderWithoutAJarIsRefusedAndNothingIsKept() async throws {
        _ = try TestCore.dataDirectory()
        let folder = try TestDirectory.make("no-jar")
        try TestDirectory.write("server-port=25565\n", to: "server.properties", in: folder)
        let model = ImportServerModel()

        await model.choose(folder: folder)

        #expect(model.showsNoJar)
        #expect(model.phase == .choosing)
        #expect(model.analysis == nil)
        #expect(model.failure == nil)
    }

    @Test func aFileInsteadOfAFolderFailsToAnalyze() async throws {
        _ = try TestCore.dataDirectory()
        let file = try TestDirectory.write("not a folder", to: "file.txt", in: TestDirectory.make("picked"))
        let model = ImportServerModel()

        await model.choose(folder: file)

        #expect(model.failure != nil)
        #expect(model.phase == .choosing)
        #expect(model.analysis == nil)
    }

    @Test func aMissingFolderFailsToAnalyze() async throws {
        _ = try TestCore.dataDirectory()
        let folder = try TestDirectory.make("missing").appendingPathComponent("gone", isDirectory: true)
        let model = ImportServerModel()

        await model.choose(folder: folder)

        #expect(model.failure != nil)
        #expect(model.phase == .choosing)
    }

    @Test func aPaperFolderFillsTheFormFromItsJarAndProperties() async throws {
        _ = try TestCore.dataDirectory()
        let folder = try paperFolder()
        let model = ImportServerModel()

        await model.choose(folder: folder)

        #expect(model.phase == .ready)
        #expect(model.name == folder.lastPathComponent)
        #expect(model.software == "Paper")
        #expect(model.version == "1.21.10")
        #expect(model.portText == "25577")
        #expect(model.softwareWasDetected)
        #expect(model.isValid)
        #expect(model.failure == nil)
    }

    @Test func aFolderOfUnknownSoftwareFillsTheDefaults() async throws {
        _ = try TestCore.dataDirectory()
        let folder = try unknownFolder()
        let model = ImportServerModel()

        await model.choose(folder: folder)

        #expect(model.phase == .ready)
        #expect(model.software == CreateServerModel.defaultSoftware)
        #expect(model.version.isEmpty)
        #expect(model.portText == ServerNumbers.defaultPort)
        #expect(!model.softwareWasDetected)
        // A blank version is allowed for an import.
        #expect(model.isValid)
    }

    @Test func choosingAgainReplacesThePickAndExpiresItsToken() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        let oldToken = try #require(model.analysis?.token)

        let second = try unknownFolder()
        await model.choose(folder: second)

        let error = await tokenError(oldToken)
        #expect(model.name == second.lastPathComponent)
        #expect(error?.code == "import.session_expired")
    }

    @Test func discardingForgetsTheFolderAndExpiresItsToken() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        let token = try #require(model.analysis?.token)

        model.discard()

        let error = await tokenError(token)
        #expect(model.analysis == nil)
        #expect(model.phase == .choosing)
        #expect(!model.isValid)
        #expect(error?.code == "import.session_expired")
    }

    // MARK: Importing through the core

    @Test func importingCopiesTheFolderIntoANewServer() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        let name = "imported-\(UUID().uuidString.prefix(8))"
        model.name = "  \(name)  "
        model.portText = "25578"
        model.memoryText = "3"
        model.version = " 1.21.10 "

        let created = await model.importServer()

        let info = try #require(created)
        #expect(info.server.name == name)
        #expect(info.server.software == "Paper")
        #expect(info.server.version == "1.21.10")
        #expect(info.server.port == 25578)
        #expect(info.server.memoryMb == 3072)
        #expect(info.jarInstalled)
        let root = URL(fileURLWithPath: info.server.path)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("world/level.dat").path))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("paper-1.21.10-123.jar").path))
        #expect(model.analysis == nil)
        #expect(model.failure == nil)
        await deleteServer(info.server.id)
    }

    @Test func anExpiredPickFailsTheImportAndKeepsTheForm() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        let analysis = try #require(model.analysis)
        // The core forgets the folder, as it does after the session times out.
        CoreClient.cancelServerImport(token: analysis.token)
        let name = model.name

        let created = await model.importServer()

        let exists = try await serverExists(named: name)
        #expect(created == nil)
        #expect(model.failure?.code == "import.session_expired")
        #expect(model.phase == .ready)
        #expect(model.analysis != nil)
        #expect(!exists)
    }

    @Test func aFolderThatVanishedAfterThePickFailsTheCopy() async throws {
        _ = try TestCore.dataDirectory()
        let folder = try paperFolder()
        let model = ImportServerModel()
        await model.choose(folder: folder)
        let name = "vanished-\(UUID().uuidString.prefix(8))"
        model.name = name
        try FileManager.default.removeItem(at: folder)

        let created = await model.importServer()

        let exists = try await serverExists(named: name)
        #expect(created == nil)
        #expect(model.failure != nil)
        #expect(model.phase == .ready)
        #expect(model.analysis != nil)
        #expect(!exists)
    }

    @Test func aBadNameIsRefusedBeforeTheCore() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        model.name = "a/b"

        let created = await model.importServer()

        #expect(created == nil)
        #expect(model.failure == nil)
        #expect(model.phase == .ready)
    }

    @Test func aBadPortIsRefusedBeforeTheCore() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        model.portText = "0"

        let created = await model.importServer()

        #expect(created == nil)
        #expect(model.failure == nil)
        #expect(model.phase == .ready)
    }

    @Test func anImportAlreadyRunningStartsNoSecond() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())
        model.showProgressForCapture(.resolving)

        let created = await model.importServer()

        #expect(created == nil)
        #expect(model.phase == .creating(.resolving))
    }

    @Test func cancelingWhenNothingRunsKeepsThePick() async throws {
        _ = try TestCore.dataDirectory()
        let model = ImportServerModel()
        await model.choose(folder: try paperFolder())

        model.cancel()

        #expect(model.phase == .ready)
        #expect(model.failure == nil)
        #expect(model.analysis != nil)
    }

    @Test func everyMessageHasJapaneseText() {
        for key in ["addServer.name.required", "native.import.nameInvalid"] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
