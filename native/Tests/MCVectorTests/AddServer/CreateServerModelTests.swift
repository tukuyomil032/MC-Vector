// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// CreateServerModel. The form rules are checked without the core. Servers are
/// created through the real core with software that does not download a jar
/// (Spigot, Purpur), so nothing reaches the network. Every server these tests
/// make is deleted again. The core has no call to delete a template, so the
/// templates saved here stay in the test process's data folder. Serialized.
@Suite("CreateServerModel", .serialized)
@MainActor
struct CreateServerModelTests {
    private func deleteServer(_ id: String) async {
        _ = try? await CoreClient.deleteServer(id: id)
    }

    private func serverExists(named name: String) async throws -> Bool {
        let servers = try await CoreClient.servers()
        return servers.contains { $0.name == name }
    }

    /// Creates a server straight through the core, for software that installs no jar.
    /// Purpur is accepted by the core but not offered in the form, so the form
    /// cannot make it; the templates tests need it.
    private func makeServer(
        software: String = "Spigot", version: String = "1.21.10", port: UInt32 = 25591, memory: UInt32 = 2,
        profile: String? = nil, group: String? = nil
    ) async throws -> ServerProfile {
        _ = try TestCore.dataDirectory()
        let input = NewServerInput(
            operationId: UUID().uuidString.lowercased(), name: "create-\(UUID().uuidString.prefix(8))",
            profileName: profile, groupName: group, software: software, version: version, port: port,
            memoryGb: memory, templateId: nil, importToken: nil)
        let created = try await CoreClient.createServer(input) { _ in }
        return created.server
    }

    /// A form for a Spigot server with a unique name.
    private func spigotForm(port: String = "25591") -> CreateServerModel {
        let model = CreateServerModel()
        model.name = "create-\(UUID().uuidString.prefix(8))"
        model.software = "Spigot"
        model.portText = port
        model.memoryText = "2"
        return model
    }

    // MARK: Form defaults

    @Test func aNewFormStartsWithTheDefaults() {
        let model = CreateServerModel(versions: ["1.21.10"])
        #expect(model.software == CreateServerModel.defaultSoftware)
        #expect(model.version == CreateServerModel.defaultVersion)
        #expect(model.portText == ServerNumbers.defaultPort)
        #expect(model.memoryText == ServerNumbers.defaultMemory)
        #expect(model.templateID == nil)
        #expect(model.phase == .editing)
        #expect(!model.isCreating)
        #expect(!model.showsErrors)
        #expect(model.failure == nil)
        #expect(model.templates.isEmpty)
        #expect(UUID(uuidString: model.operationID) != nil)
    }

    // MARK: Name

    @Test(arguments: ["", "   ", "\t"])
    func aBlankNameIsRequired(name: String) {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.name = name
        #expect(model.nameError == L10n.t("addServer.name.required"))
        #expect(!model.isValid)
    }

    @Test(arguments: ["my server", "../x", "naïve", "a.b", "a/b", "a\\b", "a:b"])
    func aNameWithOtherCharactersIsInvalid(name: String) {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.name = name
        #expect(model.nameError == L10n.t("addServer.name.invalid"))
    }

    @Test(arguments: ["a", "Survival_01", "my-server", "  trimmed  "])
    func lettersDigitsUnderscoresAndDashesAreValidAfterTrimming(name: String) {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.name = name
        #expect(model.nameError == nil)
    }

    @Test func aNameIsLimitedTo128Characters() {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.name = String(repeating: "a", count: 128)
        #expect(model.nameError == nil)
        model.name = String(repeating: "a", count: 129)
        #expect(model.nameError == L10n.t("addServer.name.invalid"))
    }

    // MARK: Port, memory and validity

    @Test func portAndMemoryComeFromTheTypedText() {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.portText = "8080"
        model.memoryText = " 16 "
        #expect(model.port == 8080)
        #expect(model.memoryGB == 16)
        model.portText = "0"
        #expect(model.port == nil)
        model.memoryText = "1025"
        #expect(model.memoryGB == nil)
    }

    @Test func theFormIsValidOnlyWhenEveryFieldIs() {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.name = "survival"
        #expect(model.isValid)

        model.name = ""
        #expect(!model.isValid)
        model.name = "survival"

        model.portText = ""
        #expect(!model.isValid)
        model.portText = "25565"

        model.memoryText = "x"
        #expect(!model.isValid)
        model.memoryText = "4"

        model.version = ""
        #expect(!model.isValid)
        model.version = "1.21.10"

        model.software = "Nope"
        #expect(!model.isValid)
        model.software = "Paper"
        #expect(model.isValid)
    }

    @Test func noSoftwareToChooseFromMakesTheFormInvalid() {
        let model = CreateServerModel(softwareOptions: [], versions: ["1.21.10"])
        model.name = "survival"
        #expect(model.selectedSoftware == nil)
        #expect(!model.isValid)
    }

    @Test func theSelectedSoftwareIsOneOfThePickerChoices() {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.software = "Paper"
        #expect(model.selectedSoftware?.name == "Paper")
        // Purpur is accepted by the core but not offered in the form.
        model.software = "Purpur"
        #expect(model.selectedSoftware == nil)
    }

    // MARK: Versions

    @Test func theVersionsAreTheBundledListInOrder() {
        let model = CreateServerModel(versions: ["1.21.10", "1.20.4"])
        #expect(model.versions == ["1.21.10", "1.20.4"])
    }

    @Test func theBundledVersionsComeFromTheAppResource() throws {
        let resources = try #require(
            Bundle(url: TestDirectory.nativeDirectory.appendingPathComponent("Resources", isDirectory: true)))
        let versions = CreateServerModel.loadBundledVersions(bundle: resources)
        #expect(versions.contains(CreateServerModel.defaultVersion))
        #expect(versions.count > 10)
    }

    @Test func aBundleWithoutTheListFallsBackToTheDefaultVersion() throws {
        let folder = try TestDirectory.make("bundle-empty")
        let bundle = try #require(Bundle(url: folder))
        #expect(CreateServerModel.loadBundledVersions(bundle: bundle) == [CreateServerModel.defaultVersion])
    }

    @Test func aVersionsFileIsReadFromItsBundle() throws {
        let folder = try TestDirectory.make("bundle-versions")
        try TestDirectory.write(#"{"versions":["2.0","1.0"]}"#, to: "minecraft-versions.json", in: folder)
        let bundle = try #require(Bundle(url: folder))
        #expect(CreateServerModel.loadBundledVersions(bundle: bundle) == ["2.0", "1.0"])
    }

    @Test func aBrokenVersionsFileFallsBackToTheDefaultVersion() throws {
        let folder = try TestDirectory.make("bundle-broken")
        try TestDirectory.write("not json", to: "minecraft-versions.json", in: folder)
        let bundle = try #require(Bundle(url: folder))
        #expect(CreateServerModel.loadBundledVersions(bundle: bundle) == [CreateServerModel.defaultVersion])
    }

    // MARK: Templates without the core

    @Test func anUnknownOrMissingTemplateChangesNothing() {
        let model = CreateServerModel(versions: ["1.21.10"])
        model.portText = "1234"
        model.templateID = "not-a-template"
        #expect(model.software == CreateServerModel.defaultSoftware)
        #expect(model.portText == "1234")
        model.templateID = nil
        #expect(model.portText == "1234")
        #expect(model.versions == ["1.21.10"])
    }

    // MARK: Creating through the core

    @Test func creatingAServerFromTheFormMakesARealOne() async throws {
        _ = try TestCore.dataDirectory()
        let model = spigotForm()
        model.version = "1.21.10"
        model.profileName = "  Survival  "
        model.groupName = "   "
        let name = model.name

        let created = await model.create()

        let info = try #require(created)
        #expect(info.server.name == name)
        #expect(info.server.software == "Spigot")
        #expect(info.server.version == "1.21.10")
        #expect(info.server.port == 25591)
        #expect(info.server.memoryMb == 2048)
        #expect(info.server.profileName == "Survival")
        #expect(info.server.groupName == nil)
        #expect(!info.jarInstalled)
        #expect(FileManager.default.fileExists(atPath: info.server.path))
        #expect(model.failure == nil)
        #expect(model.showsErrors)
        await deleteServer(info.server.id)
    }

    @Test func anInvalidFormCreatesNothingAndShowsItsErrors() async throws {
        _ = try TestCore.dataDirectory()
        let model = spigotForm(port: "0")
        let name = model.name

        let created = await model.create()

        let exists = try await serverExists(named: name)
        #expect(created == nil)
        #expect(model.showsErrors)
        #expect(model.phase == .editing)
        #expect(model.failure == nil)
        #expect(!exists)
    }

    @Test func aBlankNameIsRefusedBeforeTheCore() async throws {
        _ = try TestCore.dataDirectory()
        let model = spigotForm()
        model.name = "   "

        let created = await model.create()

        #expect(created == nil)
        #expect(model.failure == nil)
        #expect(model.phase == .editing)
    }

    @Test func theCoreRefusesAVersionTooLongAndTheFormKeepsItsValues() async throws {
        _ = try TestCore.dataDirectory()
        let model = spigotForm()
        model.version = String(repeating: "1", count: 129)
        let name = model.name

        let created = await model.create()

        let exists = try await serverExists(named: name)
        #expect(created == nil)
        #expect(model.failure?.code == "server.invalid_request")
        #expect(model.phase == .editing)
        #expect(model.name == name)
        #expect(model.version.count == 129)
        #expect(!exists)
    }

    @Test func aCreationAlreadyRunningStartsNoSecond() async throws {
        _ = try TestCore.dataDirectory()
        let model = spigotForm()
        let name = model.name
        model.showProgressForCapture(.resolving)

        let created = await model.create()

        let exists = try await serverExists(named: name)
        #expect(created == nil)
        #expect(model.phase == .creating(.resolving))
        #expect(!exists)
    }

    @Test func cancelingWhenNothingRunsChangesNothing() {
        let model = spigotForm()
        model.cancel()
        #expect(model.phase == .editing)
        #expect(model.failure == nil)
    }

    // MARK: Templates from the core

    @Test func savedTemplatesAreListed() async throws {
        let server = try await makeServer(profile: "Survival")
        let templateName = "template-\(UUID().uuidString.prefix(8))"
        try await CoreClient.saveTemplate(fromServer: server.id, name: templateName)

        let model = CreateServerModel(versions: ["1.21.10"])
        await model.loadTemplates()

        #expect(model.templates.contains { $0.name == templateName })
        await deleteServer(server.id)
    }

    @Test func aTemplateFillsEverythingButTheName() async throws {
        let server = try await makeServer(
            software: "Purpur", version: "1.99.0-test", port: 25592, memory: 3, profile: "Survival", group: "Main")
        let templateName = "template-\(UUID().uuidString.prefix(8))"
        try await CoreClient.saveTemplate(fromServer: server.id, name: templateName)

        let model = CreateServerModel(versions: ["1.21.10"])
        await model.loadTemplates()
        let template = try #require(model.templates.first(where: { $0.name == templateName }))
        model.name = "keep-me"
        model.templateID = template.id

        // Purpur is not in the picker, so the default software is used.
        #expect(model.software == CreateServerModel.defaultSoftware)
        #expect(model.version == "1.99.0-test")
        #expect(model.versions == ["1.99.0-test", "1.21.10"])
        #expect(model.portText == "25592")
        #expect(model.memoryText == "3")
        #expect(model.profileName == "Survival")
        #expect(model.groupName == "Main")
        #expect(model.name == "keep-me")
        await deleteServer(server.id)
    }

    @Test func aTemplateSoftwareOnThePickerIsKept() async throws {
        let server = try await makeServer(software: "Spigot")
        let templateName = "template-\(UUID().uuidString.prefix(8))"
        try await CoreClient.saveTemplate(fromServer: server.id, name: templateName)

        let model = CreateServerModel(versions: ["1.21.10"])
        await model.loadTemplates()
        model.templateID = try #require(model.templates.first(where: { $0.name == templateName })).id

        #expect(model.software == "Spigot")
        await deleteServer(server.id)
    }

    @Test func aTemplateVersionThatIsBundledIsNotAddedAgain() async throws {
        let server = try await makeServer(version: "1.21.10")
        let templateName = "template-\(UUID().uuidString.prefix(8))"
        try await CoreClient.saveTemplate(fromServer: server.id, name: templateName)

        let model = CreateServerModel(versions: ["1.21.10", "1.20.4"])
        await model.loadTemplates()
        model.templateID = try #require(model.templates.first(where: { $0.name == templateName })).id

        #expect(model.version == "1.21.10")
        #expect(model.versions == ["1.21.10", "1.20.4"])
        await deleteServer(server.id)
    }

    @Test func aTemplateWithoutAVersionUsesTheDefaultVersion() async throws {
        // An imported folder with no version in its name or properties has a blank version.
        _ = try TestCore.dataDirectory()
        let folder = try TestDirectory.make("blank-version")
        try TestDirectory.write("stand-in jar\n", to: "server.jar", in: folder)
        let analysis = try await CoreClient.beginServerImport(folder: folder)
        let input = NewServerInput(
            operationId: UUID().uuidString.lowercased(), name: "create-\(UUID().uuidString.prefix(8))",
            profileName: nil, groupName: nil, software: "Vanilla", version: "", port: 25593, memoryGb: 1,
            templateId: nil, importToken: analysis.token)
        let created = try await CoreClient.createServer(input) { _ in }
        let templateName = "template-\(UUID().uuidString.prefix(8))"
        try await CoreClient.saveTemplate(fromServer: created.server.id, name: templateName)

        let model = CreateServerModel(versions: ["1.21.10", "1.20.4"])
        await model.loadTemplates()
        model.version = "1.20.4"
        model.templateID = try #require(model.templates.first(where: { $0.name == templateName })).id

        #expect(model.version == CreateServerModel.defaultVersion)
        #expect(model.versions == ["1.21.10", "1.20.4"])
        await deleteServer(created.server.id)
    }

    @Test func everyMessageHasJapaneseText() {
        for key in ["addServer.name.required", "addServer.name.invalid"] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
