// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// "Create a new server" (React AddServerModal): the same fields in the same
/// order, as a grouped form. While the server is created the form is replaced
/// by the progress, which can be stopped.
struct CreateServerSheet: View {
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(OnboardingCoordinator.self) private var onboarding
    @State private var model: CreateServerModel

    init(model: CreateServerModel = CreateServerModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            if case .creating(let stage) = model.phase {
                CreationProgressView(
                    title: L10n.t("addServer.title"),
                    downloadingLabel: CreateServerRules.downloadingLabel(
                        software: model.software, version: model.version),
                    workingLabel: L10n.t("native.addServer.resolving"),
                    stage: stage
                )
                .transition(.motionFade)
            } else {
                CreateServerForm(model: model)
                    .transition(.motionFade)
            }
        }
        .animation(Motion.spring, value: model.isCreating)
        .frame(width: 520)
        .interactiveDismissDisabled(model.isCreating)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.t(CreateServerRules.cancelKey(isCreating: model.isCreating))) {
                    if model.isCreating { model.cancel() } else { app.activeSheet = nil }
                }
                .glassButtonStyle()
            }
            if !model.isCreating {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.create")) {
                        Task { await create() }
                    }
                    .glassButtonStyle(prominent: true)
                    .disabled(CreateServerRules.createDisabled(showsErrors: model.showsErrors, isValid: model.isValid))
                }
            }
        }
        .alert(
            L10n.t("server.toast.createFailed"),
            isPresented: Binding(
                get: { model.failure != nil },
                set: { if !$0 { model.failure = nil } }
            ),
            presenting: model.failure
        ) { _ in
            Button(L10n.t("common.close")) { model.failure = nil }
        } message: { error in
            Text(error.uiText)
        }
        .task { await model.loadTemplates() }
    }

    private func create() async {
        onboarding.guide.creationBegan()
        guard let created = await model.create() else { return onboarding.guide.creationEnded() }
        app.activeSheet = nil
        await app.reloadServers()
        app.selectServer(created.server.id)
        onboarding.guide.creationEnded(created.server.id, jarInstalled: created.jarInstalled)
        let toast = CreateServerRules.createdToast(jarInstalled: created.jarInstalled)
        feedback.toast(toast.kind, L10n.t(toast.key, ["name": created.server.name]))
    }
}

private struct CreateServerForm: View {
    @Bindable var model: CreateServerModel

    var body: some View {
        Form {
            FormTitle(text: L10n.t("addServer.title"))
            if CreateServerRules.showsTemplates(model.templates) {
                Section {
                    FormChoiceRow(title: L10n.t("addServer.template.label")) {
                        GlassChoiceButton(
                            selection: $model.templateID,
                            options: [String?.none] + model.templates.map { String?.some($0.id) },
                            title: { id in CreateServerRules.templateTitle(model.templates, selected: id) }
                        )
                    }
                }
            }

            Section {
                TextField(
                    L10n.t("addServer.name.label"), text: $model.name,
                    prompt: Text(L10n.t("addServer.name.placeholder"))
                )
                .onChange(of: model.name) { model.showsErrors = true }
                TextField(
                    L10n.t("addServer.profileName.label"),
                    text: $model.profileName,
                    prompt: Text(L10n.t("addServer.profileName.placeholder"))
                )
                TextField(
                    L10n.t("addServer.groupName.label"),
                    text: $model.groupName,
                    prompt: Text(L10n.t("addServer.groupName.placeholder"))
                )
            } footer: {
                if let error = CreateServerRules.nameFooterError(
                    showsErrors: model.showsErrors, nameError: model.nameError)
                {
                    FieldError(error)
                        .transition(.motionRise)
                } else {
                    Text(L10n.t("native.addServer.savePath"))
                }
            }

            Section {
                SoftwarePicker(options: model.softwareOptions, selection: $model.software)
                VersionMenu(
                    title: L10n.t("addServer.version.label"), versions: model.versions, selection: $model.version)
            } footer: {
                Text(
                    L10n.t(
                        CreateServerRules.jarNoteKey(automaticJar: model.selectedSoftware?.automaticJar == true)))
            }

            PortMemorySection(portText: $model.portText, memoryText: $model.memoryText)
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .animation(Motion.standard, value: model.showsErrors ? model.nameError : nil)
        .animation(Motion.standard, value: model.templates.count)
    }
}

/// The Create sheet's rules and texts, apart from its views.
enum CreateServerRules {
    /// Cancel stops a running creation; otherwise it closes the sheet.
    static func cancelKey(isCreating: Bool) -> String {
        isCreating ? "native.addServer.cancel" : "common.cancel"
    }

    /// Create stays enabled until errors have shown and the form is still invalid.
    static func createDisabled(showsErrors: Bool, isValid: Bool) -> Bool {
        showsErrors && !isValid
    }

    /// The name's footer shows its error once errors show; before that it says where the server is saved.
    static func nameFooterError(showsErrors: Bool, nameError: String?) -> String? {
        showsErrors ? nameError : nil
    }

    /// Whether the jar is downloaded for the user or has to be placed by hand.
    static func jarNoteKey(automaticJar: Bool) -> String {
        automaticJar ? "native.addServer.automaticJar" : "native.addServer.manualJar"
    }

    /// The picked template's name; "No template" when none is picked or the template is gone.
    static func templateTitle(_ templates: [ServerTemplateInfo], selected id: String?) -> String {
        if let id, let template = templates.first(where: { $0.id == id }) { return template.name }
        return L10n.t("addServer.template.none")
    }

    /// The template picker appears only when there are templates.
    static func showsTemplates(_ templates: [ServerTemplateInfo]) -> Bool {
        !templates.isEmpty
    }

    /// Success when the jar was installed; otherwise a note that the jar must be placed by hand.
    static func createdToast(jarInstalled: Bool) -> (kind: FeedbackCenter.ToastKind, key: String) {
        jarInstalled ? (.success, "server.toast.created") : (.info, "native.addServer.createdManualJar")
    }

    /// The progress line while the jar downloads.
    static func downloadingLabel(software: String, version: String) -> String {
        L10n.t("server.toast.downloadingServer", ["software": software, "version": version])
    }
}
