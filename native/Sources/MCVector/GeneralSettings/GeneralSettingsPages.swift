// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The General Settings categories (React ServerSettings sections).
enum GeneralSettingsCategory: String, CaseIterable, Identifiable, Sendable {
    case basic
    case runtime
    case jvm
    case autoRestart
    case autoBackup
    case notifications
    /// The ngrok card; drawn by NgrokSettingsPage, listed here for the search.
    case publicAccess

    var id: String { rawValue }

    var titleKey: String { "native.serverSettings.general.\(rawValue)" }

    /// Sections (title key suffix, row title keys) of the rows always shown,
    /// in page order; the settings search lists rows under these titles.
    var sections: [(id: String, rows: [String])] {
        switch self {
        case .basic:
            [
                ("name", ["serverSettings.serverName", "serverSettings.profileName", "serverSettings.groupName"]),
                ("version", ["serverSettings.serverSoftware", "serverSettings.version"]),
                ("location", ["serverSettings.savePath"]),
            ]
        case .runtime:
            [
                ("java", ["serverSettings.javaRuntime"]),
                ("memoryPort", ["serverSettings.memory", "serverSettings.port"]),
            ]
        case .jvm: [("jvm", ["serverSettings.jvmArgs.presetsLabel", "serverSettings.jvmArgs.customLabel"])]
        case .autoRestart:
            [
                (
                    "autoRestart",
                    [
                        "serverSettings.autoRestart.title", "serverSettings.autoRestart.maxRetries",
                        "serverSettings.autoRestart.delaySeconds",
                    ]
                )
            ]
        case .autoBackup:
            [
                ("autoBackup", ["serverSettings.autoBackup.title", "serverSettings.autoBackup.scheduleType"]),
                ("retention", ["serverSettings.autoBackup.retainCount", "serverSettings.autoBackup.retainDays"]),
            ]
        case .notifications:
            [
                ("notifyEvents", ["serverSettings.notifications.onCrash", "serverSettings.notifications.onStart"]),
                (
                    "notifyCpu",
                    ["serverSettings.notifications.onHighCpu", "serverSettings.notifications.cpuThreshold"]
                ),
            ]
        case .publicAccess:
            [("ngrok", ["serverSettings.ngrok.title", "serverSettings.ngrok.changeToken"])]
        }
    }
}

/// The General Settings pages' texts, apart from their views.
enum GeneralSettingsRules {
    /// "Java 21 · 21.0.4 · Managed".
    static func runtimeLabel(_ runtime: JavaRuntimeRecord) -> String {
        var parts = [L10n.t("javaManager.versionTitle", ["version": runtime.major])]
        if let version = runtime.version { parts.append(version) }
        parts.append(L10n.t(runtime.origin == .managed ? "native.java.managed" : "native.java.custom"))
        return parts.joined(separator: " · ")
    }

    /// Under Automatic: which Java the next start will use, or what is
    /// missing; nil for an explicit choice.
    static func javaCaption(_ choice: JavaSelection) -> String? {
        switch choice {
        case .installed(_, let major, _, _, _):
            L10n.t("native.serverSettings.javaAutoInstalled", ["major": major])
        case .system(let major):
            major.map { L10n.t("native.serverSettings.javaAutoSystemMajor", ["major": $0]) }
                ?? L10n.t("native.serverSettings.javaAutoSystem")
        case .missing(let required, _):
            L10n.t("native.serverSettings.javaAutoMissing", ["major": required])
        case .explicit, .systemDefault:
            nil
        }
    }
}

/// A page of the Server tile: its General Settings categories, each as titled sections.
struct GeneralSettingsPage: View {
    let page: ServerPage
    let model: GeneralSettingsModel

    var body: some View {
        switch model.load {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let error):
            ContentUnavailableView {
                Label(L10n.t("native.serverSettings.loadFailed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.uiText)
            } actions: {
                Button(L10n.t("properties.retry")) { Task { await model.reload() } }
                    .glassButtonStyle()
            }
        case .loaded:
            Form {
                ForEach(page.categories) { category in
                    GeneralRows(category: category, model: model)
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// The rows of one General Settings category, as Form sections.
private struct GeneralRows: View {
    let category: GeneralSettingsCategory
    let model: GeneralSettingsModel
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @State private var showsUpgrade = false
    @State private var versionStatus: ServerJarVersionStatus?
    @State private var javaRuntimes: [JavaRuntimeRecord] = []
    @State private var javaResolution: JavaResolution?

    var body: some View {
        if model.draft != nil {
            switch category {
            case .basic: basic
            case .runtime: runtime
            case .jvm: jvm
            case .autoRestart: autoRestart
            case .autoBackup: autoBackup
            case .notifications: notifications
            case .publicAccess: EmptyView()
            }
        }
    }

    // MARK: Bindings

    private func field<Value>(_ keyPath: WritableKeyPath<ServerSettingsUpdate, Value>, _ fallback: Value)
        -> Binding<Value>
    {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? fallback },
            set: { model.draft?[keyPath: keyPath] = $0 })
    }

    /// A whole-number field as text for RollingNumberField.
    private func number<Value: BinaryInteger>(_ keyPath: WritableKeyPath<ServerSettingsUpdate, Value>)
        -> Binding<String>
    {
        Binding(
            get: { model.draft.map { String($0[keyPath: keyPath]) } ?? "" },
            set: { text in if let value = Int(text) { model.draft?[keyPath: keyPath] = Value(clamping: value) } })
    }

    private func toggle(_ keyPath: WritableKeyPath<ServerSettingsUpdate, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? false },
            set: { value in withAnimation(Motion.snappy) { model.draft?[keyPath: keyPath] = value } })
    }

    private var draft: ServerSettingsUpdate { model.draft! }

    // MARK: Sections

    private func header(_ id: String) -> some View {
        Text(L10n.t("native.settings.serverSection.\(id)"))
    }

    @ViewBuilder
    private var basic: some View {
        Section {
            SettingsRow(key: "serverSettings.serverName") {
                TextField(L10n.t("serverSettings.serverName"), text: field(\.name, ""))
                    .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 260)
            }
            SettingsRow(key: "serverSettings.profileName") {
                TextField(
                    L10n.t("serverSettings.profileName"), text: field(\.profileName, ""),
                    prompt: Text(L10n.t("serverSettings.profileNamePlaceholder"))
                )
                .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 260)
            }
            SettingsRow(key: "serverSettings.groupName") {
                TextField(
                    L10n.t("serverSettings.groupName"), text: field(\.groupName, ""),
                    prompt: Text(L10n.t("serverSettings.groupNamePlaceholder"))
                )
                .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 260)
            }
        } header: {
            header("name")
        }
        Section {
            // Software and version change only through the wizard, which
            // replaces the server JAR; here they are read-only.
            SettingsRow(key: "serverSettings.serverSoftware") {
                Text(draft.software).foregroundStyle(.secondary)
            }
            SettingsRow(
                key: "serverSettings.version",
                note: versionMismatch.map { L10n.t("native.upgrade.mismatch", ["version": $0]) }
            ) {
                HStack(spacing: 10) {
                    Text(draft.version).monospacedDigit().foregroundStyle(.secondary)
                    if versionMismatch != nil {
                        Button(L10n.t("native.upgrade.syncFromJar")) { Task { await syncVersion() } }
                            .glassButtonStyle()
                            .transition(.opacity)
                    }
                    Button(L10n.t("native.upgrade.changeButton")) { showsUpgrade = true }
                        .glassButtonStyle()
                        .sheet(isPresented: $showsUpgrade) {
                            UpgradeWizard(serverID: model.serverID) {
                                Task {
                                    await model.reload()
                                    await loadVersionStatus()
                                }
                            }
                        }
                        #if DEBUG
                            .task {
                                if CaptureState.requestedID == "SERVERSETTINGS-upgrade" {
                                    try? await Task.sleep(for: .milliseconds(300))
                                    showsUpgrade = true
                                }
                            }
                        #endif
                }
            }
        } header: {
            header("version")
        }
        Section {
            SettingsRow(key: "serverSettings.savePath", subtitle: model.saved?.serverPath) {
                Button(L10n.t("native.serverSettings.showInFinder")) {
                    if let path = model.saved?.serverPath {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                }
                .glassButtonStyle()
            }
        } header: {
            header("location")
        }
        .task(id: model.serverID) { await loadVersionStatus() }
    }

    /// The version the JAR reports, when it differs from the registered one.
    private var versionMismatch: String? {
        guard let status = versionStatus, status.mismatch else { return nil }
        return status.detectedVersion
    }
}

// The remaining sections and the Java runtime choice, apart so the struct
// body stays within the lint limit.
extension GeneralRows {
    @ViewBuilder
    private var runtime: some View {
        Section {
            SettingsRow(
                key: "serverSettings.javaRuntime", note: javaCaption,
                noteColor: javaMissing ? .orange : .secondary
            ) {
                HStack(spacing: 8) {
                    Picker(L10n.t("serverSettings.javaRuntime"), selection: javaSelection) {
                        Text(L10n.t("native.serverSettings.javaAutomatic")).tag(String?.none)
                        if !javaRuntimes.isEmpty { Divider() }
                        ForEach(javaRuntimes, id: \.path) { runtime in
                            Text(Self.runtimeLabel(runtime)).tag(String?.some(runtime.path))
                        }
                        Divider()
                        Text(L10n.t("serverSettings.javaSystemDefault"))
                            .tag(String?.some(CoreClient.systemJavaSentinel))
                        if let path = draft.javaPath, path != CoreClient.systemJavaSentinel,
                            !javaRuntimes.contains(where: { $0.path == path })
                        {
                            Text(path).tag(String?.some(path))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button(L10n.t("native.serverSettings.chooseJava")) { chooseJava() }
                        .glassButtonStyle()
                    Button(L10n.t("native.serverSettings.manageJavaShort")) { app.openSettings(.app(.java)) }
                        .glassButtonStyle()
                        .help(L10n.t("serverSettings.manageJava"))
                }
                .task(id: "\(draft.javaPath ?? "auto")-\(draft.version)-\(draft.software)") { await loadJava() }
            }
        } header: {
            header("java")
        }
        Section {
            SettingsRow(key: "serverSettings.memory") {
                RollingNumberField(
                    title: L10n.t("serverSettings.memory"), text: number(\.memoryMb), range: 1024...1_048_576,
                    unit: "MB", step: 512
                )
                .fixedSize()
            }
            MemoryBar(memoryMB: draft.memoryMb)
            SettingsRow(key: "serverSettings.port") {
                RollingNumberField(title: L10n.t("serverSettings.port"), text: number(\.port), range: 1...65535)
                    .fixedSize()
            }
        } header: {
            header("memoryPort")
        }
    }

    @ViewBuilder
    private var jvm: some View {
        Section {
            SettingsRow(key: "serverSettings.jvmArgs.presetsLabel") {
                Picker(L10n.t("serverSettings.jvmArgs.presetsLabel"), selection: preset) {
                    Text(L10n.t("native.serverSettings.jvmCustom")).tag(JvmPreset?.none)
                    ForEach(JvmPreset.allCases) { preset in
                        Text(L10n.t(preset.labelKey)).tag(JvmPreset?.some(preset))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("serverSettings.jvmArgs.customLabel"))
                    .infoHint(L10n.help("serverSettings.jvmArgs.customLabel") ?? "")
                TextEditor(text: field(\.jvmArgs, ""))
                    .font(.callout.monospaced())
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
            }
            .id(L10n.t("serverSettings.jvmArgs.customLabel"))
        } header: {
            header("jvm")
        }
    }

    @ViewBuilder
    private var autoRestart: some View {
        Section {
            SettingsRow(key: "serverSettings.autoRestart.title") {
                Toggle("", isOn: toggle(\.autoRestartOnCrash)).toggleStyle(.switch).labelsHidden()
            }
            if draft.autoRestartOnCrash {
                SettingsRow(key: "serverSettings.autoRestart.maxRetries") {
                    RollingNumberField(
                        title: L10n.t("serverSettings.autoRestart.maxRetries"), text: number(\.maxAutoRestarts),
                        range: 0...20
                    )
                    .fixedSize()
                }
                SettingsRow(key: "serverSettings.autoRestart.delaySeconds") {
                    RollingNumberField(
                        title: L10n.t("serverSettings.autoRestart.delaySeconds"),
                        text: number(\.autoRestartDelaySec), range: 1...300, unit: L10n.t("native.unit.seconds")
                    )
                    .fixedSize()
                }
            }
        } header: {
            header("autoRestart")
        }
    }

    @ViewBuilder
    private var autoBackup: some View {
        Section {
            SettingsRow(key: "serverSettings.autoBackup.title") {
                Toggle("", isOn: toggle(\.autoBackupEnabled)).toggleStyle(.switch).labelsHidden()
            }
            if draft.autoBackupEnabled {
                SettingsRow(key: "serverSettings.autoBackup.scheduleType") {
                    Picker(
                        L10n.t("serverSettings.autoBackup.scheduleType"),
                        selection: Binding(
                            get: { draft.autoBackupScheduleType },
                            set: { value in withAnimation(Motion.snappy) { model.draft?.autoBackupScheduleType = value }
                            }
                        )
                    ) {
                        Text(L10n.t("serverSettings.autoBackup.scheduleOptions.interval"))
                            .tag(AutoBackupScheduleType.interval)
                        Text(L10n.t("serverSettings.autoBackup.scheduleOptions.daily")).tag(
                            AutoBackupScheduleType.daily)
                        Text(L10n.t("serverSettings.autoBackup.scheduleOptions.weekly"))
                            .tag(AutoBackupScheduleType.weekly)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                switch draft.autoBackupScheduleType {
                case .interval:
                    SettingsRow(key: "serverSettings.autoBackup.intervalMinutes") {
                        RollingNumberField(
                            title: L10n.t("serverSettings.autoBackup.intervalMinutes"),
                            text: number(\.autoBackupIntervalMin), range: 1...1440, unit: L10n.t("native.unit.minutes")
                        )
                        .fixedSize()
                    }
                case .daily, .weekly:
                    if draft.autoBackupScheduleType == .weekly {
                        SettingsRow(key: "serverSettings.autoBackup.weekday") {
                            Picker(
                                L10n.t("serverSettings.autoBackup.weekday"), selection: field(\.autoBackupWeekday, 0)
                            ) {
                                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { index, key in
                                    Text(L10n.t("serverSettings.weekdays.\(key)")).tag(UInt8(index))
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    SettingsRow(key: "serverSettings.autoBackup.executionTime") {
                        DatePicker(
                            L10n.t("serverSettings.autoBackup.executionTime"), selection: backupTime,
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }
                }
                BackupTimeline(
                    type: draft.autoBackupScheduleType, intervalMinutes: draft.autoBackupIntervalMin,
                    weekday: draft.autoBackupWeekday, time: draft.autoBackupTime)
            }
        } header: {
            header("autoBackup")
        }
        if draft.autoBackupEnabled {
            Section {
                SettingsRow(key: "serverSettings.autoBackup.retainCount") {
                    RollingNumberField(
                        title: L10n.t("serverSettings.autoBackup.retainCount"),
                        text: number(\.autoBackupRetainCount), range: 0...999
                    )
                    .fixedSize()
                }
                SettingsRow(key: "serverSettings.autoBackup.retainDays") {
                    RollingNumberField(
                        title: L10n.t("serverSettings.autoBackup.retainDays"), text: number(\.autoBackupRetainDays),
                        range: 0...365, unit: L10n.t("native.unit.days")
                    )
                    .fixedSize()
                }
            } header: {
                header("retention")
            }
        }
    }

    @ViewBuilder
    private var notifications: some View {
        Section {
            SettingsRow(key: "serverSettings.notifications.onCrash") {
                Toggle("", isOn: toggle(\.notifyOnCrash)).toggleStyle(.switch).labelsHidden()
            }
            SettingsRow(key: "serverSettings.notifications.onStart") {
                Toggle("", isOn: toggle(\.notifyOnStart)).toggleStyle(.switch).labelsHidden()
            }
        } header: {
            header("notifyEvents")
        }
        Section {
            SettingsRow(key: "serverSettings.notifications.onHighCpu") {
                Toggle("", isOn: toggle(\.notifyOnHighCpu)).toggleStyle(.switch).labelsHidden()
            }
            if draft.notifyOnHighCpu {
                SettingsRow(key: "serverSettings.notifications.cpuThreshold") {
                    HStack(spacing: 10) {
                        Slider(value: cpuThreshold, in: 1...100, step: 1).frame(width: 180)
                        Text("\(draft.notifyHighCpuThreshold)%")
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(draft.notifyHighCpuThreshold)))
                            .animation(Motion.value, value: draft.notifyHighCpuThreshold)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        } header: {
            header("notifyCpu")
        }
    }

    // MARK: Helpers

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    private var preset: Binding<JvmPreset?> {
        Binding(
            get: { JvmPreset.allCases.first { $0.args == draft.jvmArgs } },
            set: { model.draft?.jvmArgs = $0?.args ?? "" })
    }

    private var cpuThreshold: Binding<Double> {
        Binding(
            get: { Double(draft.notifyHighCpuThreshold) },
            set: { model.draft?.notifyHighCpuThreshold = UInt8(clamping: Int($0)) })
    }

    /// "HH:mm" as a date for DatePicker, and back.
    private var backupTime: Binding<Date> {
        Binding(
            get: {
                let parts = draft.autoBackupTime.split(separator: ":").compactMap { Int($0) }
                let components = DateComponents(
                    hour: parts.first ?? 3, minute: parts.count > 1 ? parts[1] : 0)
                return Calendar.current.date(from: components) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.draft?.autoBackupTime = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
            })
    }

    private func loadVersionStatus() async {
        let status = try? await CoreClient.serverJarVersionStatus(serverID: model.serverID)
        withAnimation(Motion.standard) { versionStatus = status }
    }

    /// Writes the version found in the JAR to the registry.
    private func syncVersion() async {
        do {
            let status = try await CoreClient.syncVersionFromJar(serverID: model.serverID)
            withAnimation(Motion.standard) { versionStatus = status }
            await model.reload()
        } catch {
            feedback.showError(L10n.t("native.upgrade.syncFailed"), message: error.uiText)
        }
    }

    /// The draft's java_path; nil (Automatic) and empty both mean Automatic.
    private var javaSelection: Binding<String?> {
        Binding(
            get: {
                guard let path = model.draft?.javaPath, !path.isEmpty else { return nil }
                return path
            },
            set: { model.draft?.javaPath = $0 })
    }

    private static func runtimeLabel(_ runtime: JavaRuntimeRecord) -> String {
        GeneralSettingsRules.runtimeLabel(runtime)
    }

    private func loadJava() async {
        javaRuntimes = ((try? await CoreClient.javaRuntimes()) ?? []).filter(\.available).sorted { $0.major > $1.major }
        // The resolution reflects the saved settings, so show it for Automatic only
        // while the draft still says Automatic.
        javaResolution = try? await CoreClient.resolveJava(serverID: model.serverID)
    }

    private var javaMissing: Bool {
        if case .missing = javaResolution?.choice { return true }
        return false
    }

    /// Under Automatic: which Java the next start will use, or what is missing.
    private var javaCaption: String? {
        guard javaSelection.wrappedValue == nil, let resolution = javaResolution else { return nil }
        return GeneralSettingsRules.javaCaption(resolution.choice)
    }

    private func chooseJava() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L10n.t("native.serverSettings.chooseJavaMessage")
        if panel.runModal() == .OK, let url = panel.url {
            model.draft?.javaPath = url.path
        }
    }
}

/// React's JVM argument presets (src/renderer/shared/jvm-presets.ts).
enum JvmPreset: String, CaseIterable, Identifiable, Hashable {
    case aikar
    case zgc

    var id: String { rawValue }
    var labelKey: String { "serverSettings.jvmArgs.presets.\(rawValue)" }

    var args: String {
        switch self {
        case .aikar:
            "-XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200 -XX:+UnlockExperimentalVMOptions "
                + "-XX:+DisableExplicitGC -XX:+AlwaysPreTouch -XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40 "
                + "-XX:G1HeapRegionSize=8M -XX:G1ReservePercent=20 -XX:G1HeapWastePercent=5 "
                + "-XX:G1MixedGCCountTarget=4 -XX:InitiatingHeapOccupancyPercent=15 "
                + "-XX:G1MixedGCLiveThresholdPercent=90 -XX:G1RSetUpdatingPauseTimePercent=5 -XX:SurvivorRatio=32 "
                + "-XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1 -Dusing.aikars.flags=https://mcflags.emc.gs "
                + "-Daikars.new.flags=true"
        case .zgc:
            "-XX:+UseZGC -XX:+ZGenerational -XX:+UnlockExperimentalVMOptions -XX:+DisableExplicitGC -XX:+AlwaysPreTouch"
        }
    }
}
