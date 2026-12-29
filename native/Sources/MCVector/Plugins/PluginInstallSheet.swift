// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// "Install this plugin?" with the files the core plans to place, required
/// dependencies and the warnings its policy raised (React install preview).
struct PluginInstallSheet: View {
    let model: PluginsModel
    let pending: PluginsModel.PendingInstall
    @Environment(\.dismiss) private var dismiss
    @Environment(FeedbackCenter.self) private var feedback

    var body: some View {
        let preview = pending.preview
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(PluginInstallRules.titleKey(isUpdate: pending.replacing != nil)))
                    .font(.headline)
                Text(pending.title).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(preview.artifacts.enumerated()), id: \.element.id) { index, artifact in
                    if index > 0 { Divider() }
                    HStack(spacing: 10) {
                        PluginIcon(url: model.iconURL(for: artifact.project), name: artifact.title, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artifact.title).font(.body.weight(.medium))
                            Text(artifact.version).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(artifact.fileName).font(.caption.monospaced()).foregroundStyle(.secondary)
                            if let old = artifact.installedFileName {
                                Text(L10n.t("plugins.browser.dupExistingFile", ["file": old]))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(10)
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("plugins.browser.installPlanTarget", ["directory": preview.targetDirectory]))
                if let names = PluginInstallRules.dependencyNames(preview.artifacts) {
                    Text(L10n.t("plugins.browser.installPlanDependencies", ["names": names]))
                }
                ForEach(PluginInstallRules.warnings(preview.policy), id: \.key) { warning in
                    Label(L10n.t(warning.key), systemImage: warning.systemImage)
                        .foregroundStyle(.orange)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button(L10n.t("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.t(PluginInstallRules.confirmKey(isUpdate: pending.replacing != nil))) {
                    dismiss()
                    Task { await model.execute(pending, feedback: feedback) }
                }
                .glassButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
            }
            .glassButtonStyle()
        }
        .padding(20)
        .frame(width: 460)
        .task { await model.loadIcons(for: preview.artifacts) }
    }
}

/// The install sheet's texts and warnings, apart from its view.
enum PluginInstallRules {
    /// A warning the install policy raised, with its icon.
    struct Warning: Equatable {
        let key: String
        let systemImage: String
    }

    /// "Install this plugin?" for a new file; "Update" when an installed file is replaced.
    static func titleKey(isUpdate: Bool) -> String {
        isUpdate ? "plugins.browser.dupUpdate" : "plugins.browser.installPlanConfirmTitle"
    }

    static func confirmKey(isUpdate: Bool) -> String {
        isUpdate ? "plugins.browser.update" : "plugins.browser.installPlanConfirmButton"
    }

    /// The required dependencies' titles, joined; nil when there are none.
    static func dependencyNames(_ artifacts: [PluginArtifactPreview]) -> String? {
        let names = artifacts.filter(\.dependency).map(\.title)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// The warnings of a confirm policy, unknown compatibility first. The other policies raise none here.
    static func warnings(_ policy: PluginInstallPolicy) -> [Warning] {
        guard case .confirm(let unknown, let unverified) = policy else { return [] }
        var warnings: [Warning] = []
        if unknown {
            warnings.append(
                Warning(key: "plugins.browser.installPlanUnknownCompatibility", systemImage: "questionmark.circle"))
        }
        if unverified {
            warnings.append(
                Warning(key: "plugins.browser.installPlanUnverifiedWarning", systemImage: "exclamationmark.shield"))
        }
        return warnings
    }
}
