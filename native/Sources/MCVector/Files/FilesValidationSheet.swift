// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import GlassKit
import SwiftUI

/// Check Format's problems in one file.
struct FilesValidationReport: Identifiable {
    let id = UUID()
    let name: String
    let problems: [(line: Int, message: String)]
}

extension FilesHost {
    /// Checks one yml, json or properties file without opening it: a toast
    /// when it is fine, the list of problems in a sheet when it is not.
    func checkFormat(_ name: String) async {
        switch await validate(name) {
        case .ok:
            feedback?.toast(.success, L10n.t("native.files.validationOK", ["name": name]))
        case .problems(let problems):
            validationReport = FilesValidationReport(name: name, problems: problems)
        case .unsupported:
            feedback?.toast(.warning, L10n.t("native.files.validationUnsupported", ["name": name]))
        }
    }
}

/// The problems Check Format found; a row opens the file at that line.
struct FilesValidationSheet: View {
    let report: FilesValidationReport
    let open: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(
                L10n.t("native.files.validationProblems", ["name": report.name, "count": report.problems.count]),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.headline)
            .symbolRenderingMode(.multicolor)
            List(Array(report.problems.enumerated()), id: \.offset) { _, problem in
                Button {
                    dismiss()
                    open(problem.line)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(L10n.t("native.files.validationLine", ["line": problem.line]))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)
                        Text(problem.message)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("native.files.validationOpenLine"))
            }
            .listStyle(.bordered)
            .frame(minHeight: 140)
            HStack {
                Spacer()
                Button(L10n.t("native.files.toolbarEditor.done")) { dismiss() }
                    .glassButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 320)
    }
}
