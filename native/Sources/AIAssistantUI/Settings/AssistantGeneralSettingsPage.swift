// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): added; the General and Providers settings pages rebuilt from Droppy Code's own settings components for the host's settings window (placement, default CLI, approval cards, mark, CLI status and path, history); an Apple Intelligence section with its availability; a switch for each AI. Not the original Droppy Code.
import AIAssistantCore
import AppKit
import SwiftUI

/// Settings › AI Assistant: where it opens, the default CLI, the approval cards and the mark,
/// then each CLI the way Droppy Code's Providers page shows it, then the history folder.
public struct AssistantGeneralSettingsPage: View {
    @Environment(AppModel.self) private var model
    let historyFolder: URL

    @State private var providerExpansion: [ProviderKind: Bool] = [:]

    public init(historyFolder: URL) {
        self.historyFolder = historyFolder
    }

    public var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: Chrome.sectionSpacing) {
            ChromeSection(title: t("native.assistant.settings.general", "General")) {
                ChromeCard {
                    ChromeRow(
                        title: t("native.assistant.settings.placement", "Open in"),
                        detail: t(
                            "native.assistant.settings.placement.detail",
                            "The window's side panel, or a window of its own. The button at the panel's top switches it for now."
                        )
                    ) {
                        GlassPickerButton(
                            options: [
                                (
                                    AssistantPlacementDefault.panel,
                                    t("native.assistant.settings.placement.panel", "Side panel")
                                ),
                                (.window, t("native.assistant.settings.placement.window", "Window")),
                            ],
                            selection: $settings.placementDefault,
                            symbol: { $0 == .panel ? "sidebar.right" : "macwindow" })
                    }
                    ChromeRowDivider()
                    ChromeRow(
                        title: t("native.assistant.settings.defaultProvider", "Default CLI"),
                        detail: t(
                            "native.assistant.settings.defaultProvider.detail", "The CLI a new conversation starts with"
                        )
                    ) {
                        GlassPickerButton(
                            options: Self.defaultProviderChoices(
                                current: settings.defaultProvider, registry: model.providers
                            ).map { ($0, $0.displayName) },
                            selection: $settings.defaultProvider)
                    }
                    ChromeRowDivider()
                    ChromeRow(
                        title: t("native.assistant.settings.approvalDetail", "Approval cards"),
                        detail: t(
                            "native.assistant.settings.approvalDetail.detail",
                            "Detailed adds a plugin's description, downloads and needs")
                    ) {
                        GlassPickerButton(
                            options: [
                                (
                                    ApprovalDetail.standard,
                                    t("native.assistant.settings.approvalDetail.standard", "Standard")
                                ),
                                (.detailed, t("native.assistant.settings.approvalDetail.detailed", "Detailed")),
                            ],
                            selection: $settings.approvalDetail)
                    }
                    ChromeRowDivider()
                    ChromeRow(
                        title: t("native.assistant.settings.mark", "Mark"),
                        detail: t("native.assistant.settings.mark.detail", "Above a new conversation")
                    ) {
                        ChromeVisualPicker(
                            options: AssistantMarkStyle.allCases.map { ($0, Self.markTitle($0)) },
                            selection: $settings.markStyle
                        ) { style in
                            AssistantMark(style: style, size: 30)
                        }
                    }
                }
            }

            ChromeSection(title: t("native.assistant.settings.providers", "AI to use")) {
                ChromeCard {
                    ForEach(ProviderKind.allCases) { provider in
                        if provider != ProviderKind.allCases.first { ChromeRowDivider() }
                        ChromeRow(title: provider.displayName) {
                            Toggle(
                                provider.displayName,
                                isOn: Binding(
                                    get: { settings.isEnabled(provider) },
                                    set: { isOn in
                                        withAnimation(Chrome.panelSlide) { settings.setEnabled(isOn, for: provider) }
                                    })
                            )
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                }
            }

            ForEach(model.providers.availableProviders) { provider in
                let isExpanded = Binding(
                    get: { providerExpansion[provider] ?? true },
                    set: { providerExpansion[provider] = $0 })
                if provider.usesExecutable {
                    AssistantProviderSection(provider: provider, isExpanded: isExpanded)
                } else {
                    AssistantOnDeviceSection(provider: provider, isExpanded: isExpanded)
                }
            }

            ChromeSection(title: t("native.assistant.settings.history", "Conversation history")) {
                ChromeCard {
                    ChromeRow(
                        title: t("native.assistant.settings.history.folder", "Saved in"),
                        detail: historyFolder.path
                    ) {
                        Button {
                            try? FileManager.default.createDirectory(
                                at: historyFolder, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(historyFolder)
                        } label: {
                            Text(verbatim: t("native.assistant.settings.history.show", "Show in Finder"))
                                .frame(height: Chrome.rowButtonLabelHeight)
                        }
                        .assistantGlassButton()
                    }
                }
            }
        }
    }

    /// The CLIs that are switched on, and Apple Intelligence only while it can run (or when it is
    /// already the choice).
    static func defaultProviderChoices(current: ProviderKind, registry: ProviderRegistry) -> [ProviderKind] {
        let available = registry.availableProviders
        return ProviderKind.allCases.filter { provider in
            provider == current
                || available.contains(provider)
                    && (provider.usesExecutable || registry.status(provider).isAvailable)
        }
    }

    static func markTitle(_ style: AssistantMarkStyle) -> String {
        switch style {
        case .gradient: t("native.assistant.settings.mark.gradient", "Colour")
        case .raised: t("native.assistant.settings.mark.raised", "Raised")
        case .glassBadge: t("native.assistant.settings.mark.glassBadge", "Glass")
        case .tile: t("native.assistant.settings.mark.tile", "Tile")
        }
    }
}

/// One CLI, as Droppy Code's Providers page shows it: a collapsible header, then a card with
/// its status and version, the path to use, and where to get it when it is missing.
private struct AssistantProviderSection: View {
    @Environment(AppModel.self) private var model
    let provider: ProviderKind
    @Binding var isExpanded: Bool

    @State private var binaryPath = ""
    @State private var found: ResolvedExecutable?
    @State private var isChecking = true

    var body: some View {
        VStack(alignment: .leading, spacing: Chrome.sectionHeaderSpacing) {
            CollapsibleProviderHeader(
                provider: provider, isExpanded: $isExpanded,
                subject: t("native.assistant.settings.providerSubject", "CLI settings"))
            ChromeRevealLayout(fraction: isExpanded ? 1 : 0) {
                ChromeCard {
                    HStack(spacing: 12) {
                        ProviderIcon(provider: provider, size: 18)
                            .foregroundStyle(Chrome.primaryText)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: statusText)
                                .font(.system(size: 13))
                            if let version = found?.version {
                                Text(
                                    verbatim: t(
                                        "native.assistant.settings.version", "Version {version}", ["version": version])
                                )
                                .font(.system(size: 11))
                                .foregroundStyle(Chrome.secondaryText)
                            }
                        }
                        Spacer()
                        ChromeCapsule {
                            ChromeIconButton(
                                symbol: "arrow.clockwise", isEnabled: !isChecking,
                                help: t("native.assistant.settings.checkAgain", "Check again")
                            ) {
                                Task { await check() }
                            }
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, Chrome.rowControlTrailingPadding)
                    .padding(.vertical, 11)
                    ChromeRowDivider()
                    ChromeRow(
                        title: t("native.assistant.settings.binaryPath", "Binary path"),
                        detail: found?.url.path
                    ) {
                        TextField("", text: $binaryPath, prompt: Text(provider.executableName ?? ""))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 200)
                            .onSubmit { Task { await check() } }
                    }
                    if !isChecking, found == nil, let installURL = provider.installURL {
                        ChromeRowDivider()
                        ChromeRow(
                            title: t("native.assistant.settings.install", "Install"),
                            detail: t(
                                "native.assistant.settings.install.detail", "{name} was not found on your PATH.",
                                ["name": provider.displayName])
                        ) {
                            Link(destination: installURL) {
                                Text(
                                    verbatim: t(
                                        "native.assistant.settings.install.get", "Get {name}",
                                        ["name": provider.displayName])
                                )
                                .frame(height: Chrome.rowButtonLabelHeight)
                            }
                            .assistantGlassButton()
                        }
                    }
                }
            }
            .clipped()
            .disabled(!isExpanded)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
        }
        .task {
            binaryPath = model.settings.binaryPath(for: provider)
            await check()
        }
        .onChange(of: binaryPath) { _, value in
            guard value != model.settings.binaryPath(for: provider) else { return }
            model.settings.setBinaryPath(value, for: provider)
        }
    }

    private var statusText: String {
        if isChecking { return t("native.assistant.settings.checking", "Checking…") }
        return found == nil
            ? t("native.assistant.settings.notInstalled", "Not installed")
            : t("native.assistant.settings.installed", "Installed")
    }

    private func check() async {
        isChecking = true
        found = await model.providers.resolvedExecutable(for: provider, forceRefresh: true)
        isChecking = false
        if found != nil { await model.providers.loadCatalog(provider, force: true) }
    }
}

/// Apple Intelligence: whether the on-device model can run here, and where to turn it on.
private struct AssistantOnDeviceSection: View {
    @Environment(AppModel.self) private var model
    let provider: ProviderKind
    @Binding var isExpanded: Bool

    @State private var availability: OnDeviceAvailability?

    var body: some View {
        VStack(alignment: .leading, spacing: Chrome.sectionHeaderSpacing) {
            CollapsibleProviderHeader(
                provider: provider, isExpanded: $isExpanded,
                subject: t("native.assistant.settings.onDeviceSubject", "On-device model"))
            ChromeRevealLayout(fraction: isExpanded ? 1 : 0) {
                OnDeviceStatusCard(availability: availability, onCheck: check)
            }
            .clipped()
            .disabled(!isExpanded)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
        }
        .onAppear(perform: check)
    }

    private func check() {
        availability = model.providers.refreshOnDeviceAvailability().onDeviceAvailability
    }
}

/// The Apple Intelligence card: its state, a check-again button, and System Settings when
/// that is where it gets turned on.
struct OnDeviceStatusCard: View {
    let availability: OnDeviceAvailability?
    let onCheck: () -> Void

    /// Apple Intelligence & Siri in System Settings.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!

    var body: some View {
        ChromeCard {
            HStack(spacing: 12) {
                AssistantMark(style: .gradient, size: 18)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Self.statusText(availability))
                        .font(.system(size: 13))
                    Text(
                        verbatim: t(
                            "native.assistant.settings.onDevice.detail",
                            "Runs on this Mac. Nothing you write leaves it.")
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(Chrome.secondaryText)
                }
                Spacer()
                ChromeCapsule {
                    ChromeIconButton(
                        symbol: "arrow.clockwise", isEnabled: true,
                        help: t("native.assistant.settings.checkAgain", "Check again"), action: onCheck)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, Chrome.rowControlTrailingPadding)
            .padding(.vertical, 11)
            if Self.offersSettings(availability) {
                ChromeRowDivider()
                ChromeRow(
                    title: t("native.assistant.settings.onDevice.turnOn", "Turn on Apple Intelligence"),
                    detail: t(
                        "native.assistant.settings.onDevice.turnOn.detail",
                        "In System Settings › Apple Intelligence & Siri")
                ) {
                    Link(destination: Self.settingsURL) {
                        Text(verbatim: t("native.assistant.settings.onDevice.openSettings", "Open Settings"))
                            .frame(height: Chrome.rowButtonLabelHeight)
                    }
                    .assistantGlassButton()
                }
            }
        }
    }

    static func statusText(_ availability: OnDeviceAvailability?) -> String {
        guard let availability else { return t("native.assistant.settings.checking", "Checking…") }
        return t(availability.localizationKey, availability.defaultMessage)
    }

    /// System Settings helps only while Apple Intelligence is off; a model still downloading
    /// only needs time.
    static func offersSettings(_ availability: OnDeviceAvailability?) -> Bool {
        availability == .appleIntelligenceNotEnabled
    }
}
