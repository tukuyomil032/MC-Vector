// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// CreateServerSheet's rules: Cancel's meaning, when Create is enabled, the name
/// footer, the template picker, the jar note, and the toast after a create.
/// Pure values, no core.
@Suite("CreateServerSheet")
struct CreateServerSheetTests {
    private func template(_ id: String, name: String) -> ServerTemplateInfo {
        ServerTemplateInfo(
            id: id, name: name, profileName: nil, groupName: nil, version: "1.21.10", software: "Paper", port: nil,
            memoryMb: nil)
    }

    @Test func cancelStopsACreationOrClosesTheSheet() {
        #expect(CreateServerRules.cancelKey(isCreating: true) == "native.addServer.cancel")
        #expect(CreateServerRules.cancelKey(isCreating: false) == "common.cancel")
    }

    @Test func createIsOfferedUntilErrorsShowAndTheFormIsStillInvalid() {
        // A fresh form can be tried: its errors show once Create is pressed.
        #expect(!CreateServerRules.createDisabled(showsErrors: false, isValid: false))
        #expect(!CreateServerRules.createDisabled(showsErrors: false, isValid: true))
        #expect(!CreateServerRules.createDisabled(showsErrors: true, isValid: true))
        #expect(CreateServerRules.createDisabled(showsErrors: true, isValid: false))
    }

    @Test func theNameFooterShowsItsErrorOnlyOnceErrorsShow() {
        #expect(CreateServerRules.nameFooterError(showsErrors: false, nameError: "bad") == nil)
        #expect(CreateServerRules.nameFooterError(showsErrors: false, nameError: nil) == nil)
        #expect(CreateServerRules.nameFooterError(showsErrors: true, nameError: "bad") == "bad")
        #expect(CreateServerRules.nameFooterError(showsErrors: true, nameError: nil) == nil)
    }

    @Test func theJarNoteSaysWhetherTheJarIsDownloadedOrPlacedByHand() {
        #expect(CreateServerRules.jarNoteKey(automaticJar: true) == "native.addServer.automaticJar")
        #expect(CreateServerRules.jarNoteKey(automaticJar: false) == "native.addServer.manualJar")
    }

    @Test func theTemplatePickerShowsThePickedTemplatesName() {
        let templates = [template("a", name: "Survival"), template("b", name: "Creative")]
        #expect(CreateServerRules.templateTitle(templates, selected: "b") == "Creative")
        #expect(CreateServerRules.templateTitle(templates, selected: "a") == "Survival")
    }

    @Test func noTemplateOrAMissingOneShowsNoTemplate() {
        let templates = [template("a", name: "Survival")]
        #expect(CreateServerRules.templateTitle(templates, selected: nil) == L10n.t("addServer.template.none"))
        #expect(CreateServerRules.templateTitle(templates, selected: "gone") == L10n.t("addServer.template.none"))
        #expect(CreateServerRules.templateTitle([], selected: "a") == L10n.t("addServer.template.none"))
    }

    @Test func theTemplatePickerAppearsOnlyWithTemplates() {
        #expect(!CreateServerRules.showsTemplates([]))
        #expect(CreateServerRules.showsTemplates([template("a", name: "Survival")]))
    }

    @Test func aCreatedServerSaysWhetherItsJarIsInstalled() {
        let installed = CreateServerRules.createdToast(jarInstalled: true)
        #expect(installed.kind == .success)
        #expect(installed.key == "server.toast.created")

        let byHand = CreateServerRules.createdToast(jarInstalled: false)
        #expect(byHand.kind == .info)
        #expect(byHand.key == "native.addServer.createdManualJar")
    }

    @Test func theProgressLabelNamesTheSoftwareAndVersion() throws {
        #expect(
            CreateServerRules.downloadingLabel(software: "Paper", version: "1.21.10")
                == L10n.t("server.toast.downloadingServer", ["software": "Paper", "version": "1.21.10"]))
        let english = try #require(StringCatalog.entries["server.toast.downloadingServer"]?.english)
        #expect(StringCatalog.placeholders(in: english) == ["software", "version"])
    }

    @Test func everyKeyTheSheetUsesHasJapaneseText() {
        let keys = [
            "addServer.title", "addServer.template.label", "addServer.template.none", "addServer.name.label",
            "addServer.name.placeholder", "addServer.profileName.label", "addServer.profileName.placeholder",
            "addServer.groupName.label", "addServer.groupName.placeholder", "addServer.version.label",
            "native.addServer.savePath", "native.addServer.automaticJar", "native.addServer.manualJar",
            "native.addServer.cancel", "native.addServer.resolving", "native.addServer.createdManualJar",
            "server.toast.downloadingServer", "server.toast.created", "server.toast.createFailed", "common.cancel",
            "common.create", "common.close",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
