// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The Public Access page of the Server tile (React's "Public Access (ngrok)"
/// card, GEN-ngrok-*): the switch with its ONLINE badge, the guide and token
/// buttons, the address to share and the tunnel's log.
struct NgrokSettingsPage: View {
    let server: ServerProfile
    let model: NgrokModel

    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(\.openWindow) private var openWindow
    @State private var copied = false

    private var isOn: Bool { model.isOn(for: server.id) }
    private var port: Int? { server.port.map(Int.init) }

    var body: some View {
        Form {
            Section {
                SettingsRow(
                    title: L10n.t("serverSettings.ngrok.title"), description: L10n.t("serverSettings.ngrok.description")
                ) {
                    HStack(spacing: 10) {
                        if model.state.url != nil, isOn {
                            Text(L10n.t("serverSettings.ngrok.onlineBadge"))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.green.opacity(0.14), in: Capsule())
                                .overlay(Capsule().strokeBorder(.green.opacity(0.35)))
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                        progress
                        Toggle("", isOn: switchBinding)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .disabled(model.state == .stopping)
                    }
                    .animation(Motion.snappy, value: model.state)
                }
                HStack(spacing: 10) {
                    Button(L10n.t("serverSettings.ngrok.connectionGuide")) { openGuide() }
                    Button(L10n.t("serverSettings.ngrok.changeToken")) {
                        model.changeToken(serverID: server.id, port: port)
                    }
                }
                .glassButtonStyle()
            } header: {
                Text(L10n.t("native.settings.serverSection.ngrok"))
            }
            if isOn || !model.log.isEmpty {
                Section {
                    if let address = model.shareAddress, isOn {
                        SettingsRow(
                            title: L10n.t("serverSettings.ngrok.publicAddress"),
                            subtitle: L10n.t("serverSettings.ngrok.shareWithFriends")
                        ) {
                            HStack(spacing: 8) {
                                Text(address)
                                    .font(.callout.monospaced())
                                    .textSelection(.enabled)
                                    .contentTransition(.opacity)
                                Button {
                                    copy(address)
                                } label: {
                                    Label(
                                        L10n.t(copied ? "arcUi.copy.copied" : "common.copy"),
                                        systemImage: copied ? "checkmark" : "doc.on.doc"
                                    )
                                    .contentTransition(.symbolEffect(.replace))
                                }
                            }
                        }
                        .transition(.motionFade)
                    }
                    NgrokLogView(lines: model.log)
                } header: {
                    Text(L10n.t("native.settings.serverSection.ngrokStatus"))
                }
                .transition(.motionFade)
            }
        }
        .formStyle(.grouped)
        .animation(Motion.standard, value: isOn)
        .animation(Motion.standard, value: model.shareAddress)
        .task {
            await model.refresh()
            #if DEBUG
                if CaptureState.requestedID == "SERVERSETTINGS-ngrok-token" {
                    try? await Task.sleep(for: .milliseconds(300))
                    model.changeToken(serverID: server.id, port: port)
                }
            #endif
        }
        .sheet(item: Binding(get: { model.tokenSheet }, set: { model.tokenSheet = $0 })) { _ in
            NgrokTokenSheet(model: model)
        }
    }

    /// Downloading shows how far; connecting and stopping a spinner.
    @ViewBuilder
    private var progress: some View {
        switch model.state {
        case .downloading(let fraction) where isOn:
            HStack(spacing: 6) {
                ProgressView(value: fraction).frame(width: 80)
                Text(L10n.t("native.ngrok.downloading"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .transition(.motionFade)
        case .connecting where isOn, .stopping where isOn:
            ProgressView().controlSize(.small).transition(.motionFade)
        default:
            EmptyView()
        }
    }

    private var switchBinding: Binding<Bool> {
        Binding(
            get: { isOn },
            set: { value in
                Task { await model.setOn(value, serverID: server.id, port: port, feedback: feedback) }
            })
    }

    /// The guide lives in the main window.
    private func openGuide() {
        app.navigate(to: .ngrokGuide)
        openWindow(id: "main")
    }

    private func copy(_ address: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        withAnimation(Motion.snappy) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(Motion.snappy) { copied = false }
        }
    }
}

/// The tunnel's log: the newest lines in monospace, following the end.
struct NgrokLogView: View {
    let lines: [String]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if lines.isEmpty {
                        Text(L10n.t("serverSettings.ngrok.ready")).foregroundStyle(.secondary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line).id(index)
                    }
                }
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .frame(height: 120)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onChange(of: lines.count) { _, count in
                withAnimation(Motion.snappy) { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
        }
        .accessibilityLabel(L10n.t("native.ngrok.log"))
    }
}

/// "ngrok AuthToken Required" (GEN-ngrok-token-dialog): a token field that
/// can show what is typed, Cancel (writes nothing) and Save and Connect.
struct NgrokTokenSheet: View {
    let model: NgrokModel

    @Environment(FeedbackCenter.self) private var feedback
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var reveals = false
    @State private var error: String?
    @State private var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.t("serverSettings.ngrok.tokenRequired.title")).font(.title3.weight(.semibold))
            Text(L10n.t("serverSettings.ngrok.tokenRequired.description"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("serverSettings.ngrok.tokenRequired.label")).font(.callout.weight(.medium))
                HStack(spacing: 6) {
                    Group {
                        if reveals {
                            TextField(
                                "", text: $token, prompt: Text(L10n.t("serverSettings.ngrok.tokenRequired.placeholder"))
                            )
                        } else {
                            SecureField(
                                "", text: $token, prompt: Text(L10n.t("serverSettings.ngrok.tokenRequired.placeholder"))
                            )
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await save() } }
                    Button {
                        reveals.toggle()
                    } label: {
                        Image(systemName: reveals ? "eye.slash" : "eye")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.t(reveals ? "native.ngrok.hideToken" : "native.ngrok.showToken"))
                }
            }
            if let error {
                InlineErrorBanner(title: L10n.t("native.ngrok.saveFailed"), message: error).transition(.motionFade)
            }
            HStack {
                Spacer()
                Button(L10n.t("serverSettings.ngrok.tokenRequired.cancel"), role: .cancel) {
                    model.tokenSheet = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    Task { await save() }
                } label: {
                    ZStack {
                        Text(L10n.t("serverSettings.ngrok.tokenRequired.saveAndConnect")).opacity(isSaving ? 0 : 1)
                        if isSaving { ProgressView().controlSize(.small) }
                    }
                }
                .glassButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(!NgrokModel.canSave(token) || isSaving)
            }
            .glassButtonStyle()
        }
        .padding(24)
        .frame(width: 460)
        .animation(Motion.standard, value: error)
    }

    private func save() async {
        guard NgrokModel.canSave(token), !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        error = await model.saveToken(token, feedback: feedback)
    }
}
