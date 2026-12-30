// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// "Import an existing server folder" (React ImportServerModal): pick a
/// folder, check what was detected, then copy it into a new server.
struct ImportServerSheet: View {
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(OnboardingCoordinator.self) private var onboarding
    @State private var model: ImportServerModel

    init(model: ImportServerModel = ImportServerModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            if case .creating(let stage) = model.phase {
                CreationProgressView(
                    title: L10n.t("importServer.title"),
                    downloadingLabel: L10n.t("native.import.copying"),
                    workingLabel: L10n.t("native.import.copying"),
                    stage: stage
                )
                .transition(.motionFade)
            } else {
                ImportServerForm(model: model, pickFolder: pickFolder)
                    .transition(.motionFade)
            }
        }
        .animation(Motion.spring, value: model.isCreating)
        .frame(width: 520)
        .interactiveDismissDisabled(model.isCreating)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.t(ImportServerRules.cancelKey(isCreating: model.isCreating))) {
                    if model.isCreating { model.cancel() } else { app.activeSheet = nil }
                }
                .glassButtonStyle()
            }
            if !model.isCreating {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("importServer.importButton")) {
                        Task { await importServer() }
                    }
                    .glassButtonStyle(prominent: true)
                    .disabled(!model.isValid)
                }
            }
        }
        .alert(L10n.t("importServer.noJarTitle"), isPresented: $model.showsNoJar) {
            Button(L10n.t("common.close")) {}
        } message: {
            Text(L10n.t("importServer.noJarBody"))
        }
        .alert(
            L10n.t("importServer.toast.failed"),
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
        .onDisappear { model.discard() }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.t("importServer.selectButton")
        panel.message = L10n.t("importServer.folderHint")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task { await model.choose(folder: folder) }
    }

    private func importServer() async {
        onboarding.guide.creationBegan()
        guard let created = await model.importServer() else { return onboarding.guide.creationEnded() }
        app.activeSheet = nil
        await app.reloadServers()
        app.selectServer(created.server.id)
        // The import refuses a folder without a JAR, so this server can start.
        onboarding.guide.creationEnded(created.server.id)
        feedback.toast(.success, L10n.t("importServer.toast.success"))
    }
}

private struct ImportServerForm: View {
    @Bindable var model: ImportServerModel
    let pickFolder: () -> Void

    var body: some View {
        Form {
            FormTitle(text: L10n.t("importServer.title"))
            Section {
                LabeledContent(L10n.t("importServer.folderLabel")) {
                    HStack(spacing: 8) {
                        Text(model.analysis?.folderName ?? L10n.t("importServer.folderPlaceholder"))
                            .foregroundStyle(model.analysis == nil ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(
                            L10n.t(ImportServerRules.folderButtonKey(hasFolder: model.analysis != nil))
                        ) {
                            pickFolder()
                        }
                        .glassButtonStyle()
                        .disabled(model.phase == .analyzing)
                    }
                }
            } footer: {
                if model.phase == .analyzing {
                    ProgressView { Text(L10n.t("importServer.analyzing")) }
                        .progressViewStyle(.linear)
                } else {
                    Text(L10n.t(ImportServerRules.folderHintKey(hasFolder: model.analysis != nil)))
                }
            }

            if let analysis = model.analysis {
                if ImportServerRules.showsEulaWarning(eulaAccepted: analysis.eulaAccepted) {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("importServer.eulaTitle")).fontWeight(.semibold)
                                Text(L10n.t("importServer.eulaWarning")).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }

                Section {
                    TextField(L10n.t("importServer.nameLabel"), text: $model.name)
                } footer: {
                    if let error = model.nameError { FieldError(error).transition(.motionRise) }
                }

                Section {
                    SoftwarePicker(
                        options: model.softwareOptions,
                        extra: analysis.detectedSoftware,
                        selection: $model.software
                    )
                    TextField(L10n.t("importServer.versionLabel"), text: $model.version, prompt: Text("1.21.10"))
                } footer: {
                    if let key = ImportServerRules.softwareNoteKey(detected: model.softwareWasDetected) {
                        Text(L10n.t(key))
                    }
                }

                PortMemorySection(portText: $model.portText, memoryText: $model.memoryText)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        // Picking a folder unfolds the detected fields; errors fade in.
        .animation(Motion.spring, value: model.analysis?.token)
        .animation(Motion.standard, value: model.nameError)
        .animation(Motion.standard, value: model.phase)
    }
}

/// The Import sheet's rules and texts, apart from its views.
enum ImportServerRules {
    /// Cancel stops a running import; otherwise it closes the sheet.
    static func cancelKey(isCreating: Bool) -> String {
        isCreating ? "native.addServer.cancel" : "common.cancel"
    }

    /// Before a folder is picked the button asks for one; afterwards it offers another.
    static func folderButtonKey(hasFolder: Bool) -> String {
        hasFolder ? "native.import.chooseAnother" : "importServer.selectButton"
    }

    /// The folder's hint: what picking it does, or that the copy keeps the folder's files.
    static func folderHintKey(hasFolder: Bool) -> String {
        hasFolder ? "native.import.copyHint" : "importServer.folderHint"
    }

    /// The EULA warning shows while the folder's eula.txt does not accept it.
    static func showsEulaWarning(eulaAccepted: Bool) -> Bool {
        !eulaAccepted
    }

    /// Says the software is unknown when the folder did not reveal it; nil when it did.
    static func softwareNoteKey(detected: Bool) -> String? {
        detected ? nil : "native.import.softwareUnknown"
    }
}
