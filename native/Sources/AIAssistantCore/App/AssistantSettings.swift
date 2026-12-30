// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained chat and provider preferences; removed projects, Hydra, sidebar, and usage settings; exported settings used by the assistant UI; the new-conversation mark style; a switch for each provider. Not the original Droppy Code.
import Foundation
import Observation

public struct ModelPin: Codable, Hashable, Identifiable, Sendable {
    public init(provider: ProviderKind, modelID: String) {
        self.provider = provider
        self.modelID = modelID
    }
    public var provider: ProviderKind
    public var modelID: String
    public var id: String { "\(provider.rawValue)/\(modelID)" }
}
public struct ModelPreference: Codable, Hashable, Sendable {
    public var effort: String?
    public var fastMode = false
    public init(effort: String? = nil, fastMode: Bool = false) {
        self.effort = effort
        self.fastMode = fastMode
    }
}
public enum TimelineHapticStyle: String, CaseIterable, Identifiable {
    case soft, strong, none
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}
public enum ApprovalDetail: String, Codable, CaseIterable, Sendable {
    case standard, detailed
}
public enum AssistantPlacementDefault: String, Codable, CaseIterable, Identifiable, Sendable {
    case panel, window
    public var id: String { rawValue }
}
/// MC-Vector: how the mark above a new conversation is drawn (the Apple Intelligence symbol).
public enum AssistantMarkStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Filled with the colour sweep.
    case gradient
    /// Swept, with a light edge on top and a soft shadow, so it reads raised.
    case raised
    /// Swept, on a round glass badge.
    case glassBadge
    /// White on a swept rounded square, like an app icon.
    case tile
    public var id: String { rawValue }
}
@Observable @MainActor
public final class AssistantSettings: ProviderSettings {
    @ObservationIgnored private let defaults: UserDefaults
    public var defaultProvider: ProviderKind {
        didSet { defaults.set(defaultProvider.rawValue, forKey: "assistant.defaultProvider") }
    }
    public var placementDefault: AssistantPlacementDefault {
        didSet { defaults.set(placementDefault.rawValue, forKey: "assistant.placementDefault") }
    }
    public var modelList: [ModelPin] { didSet { store(modelList, "models") } }
    public var showReasoning: Bool { didSet { defaults.set(showReasoning, forKey: "assistant.showReasoning") } }
    public var recentDownloadsPicker: Bool {
        didSet { defaults.set(recentDownloadsPicker, forKey: "assistant.recentDownloadsPicker") }
    }
    public var timelineHapticStyle: TimelineHapticStyle {
        didSet { defaults.set(timelineHapticStyle.rawValue, forKey: "assistant.timelineHapticStyle") }
    }
    public var showsWorkingCard: Bool {
        didSet { defaults.set(showsWorkingCard, forKey: "assistant.showsWorkingCard") }
    }
    public var approvalDetail: ApprovalDetail {
        didSet { defaults.set(approvalDetail.rawValue, forKey: "assistant.approvalDetail") }
    }
    public var markStyle: AssistantMarkStyle {
        didSet { defaults.set(markStyle.rawValue, forKey: "assistant.markStyle") }
    }
    public var backdropOpacity: Double { didSet { defaults.set(backdropOpacity, forKey: "assistant.backdropOpacity") } }
    public var toolPermissions: [String: ToolPermission] { didSet { store(toolPermissions, "toolPermissions") } }
    public var panelSize: CGSize?
    /// The providers switched off, so that one added by an update starts switched on.
    private var disabledProviders: [String] { didSet { store(disabledProviders, "disabledProviders") } }
    private var preferences: [String: ModelPreference] { didSet { store(preferences, "preferences") } }
    private var lastModels: [String: String] { didSet { store(lastModels, "lastModels") } }
    private var lastEfforts: [String: String] { didSet { store(lastEfforts, "lastEfforts") } }
    private var binaryPaths: [String: String] { didSet { store(binaryPaths, "binaryPaths") } }
    private var cachedCatalogs: [String: [ModelOption]] { didSet { store(cachedCatalogs, "modelCatalogs") } }
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultProvider = ProviderKind(rawValue: defaults.string(forKey: "assistant.defaultProvider") ?? "") ?? .claude
        placementDefault =
            AssistantPlacementDefault(rawValue: defaults.string(forKey: "assistant.placementDefault") ?? "") ?? .panel
        showReasoning = defaults.object(forKey: "assistant.showReasoning") as? Bool ?? true
        func load<T: Decodable>(_ key: String, _: T.Type) -> T? {
            guard let data = defaults.data(forKey: "assistant." + key) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        recentDownloadsPicker = defaults.object(forKey: "assistant.recentDownloadsPicker") as? Bool ?? true
        timelineHapticStyle =
            TimelineHapticStyle(rawValue: defaults.string(forKey: "assistant.timelineHapticStyle") ?? "") ?? .soft
        showsWorkingCard = defaults.object(forKey: "assistant.showsWorkingCard") as? Bool ?? true
        approvalDetail =
            ApprovalDetail(rawValue: defaults.string(forKey: "assistant.approvalDetail") ?? "") ?? .standard
        markStyle = AssistantMarkStyle(rawValue: defaults.string(forKey: "assistant.markStyle") ?? "") ?? .gradient
        backdropOpacity = defaults.object(forKey: "assistant.backdropOpacity") as? Double ?? 0.5
        toolPermissions = load("toolPermissions", [String: ToolPermission].self) ?? [:]
        binaryPaths = load("binaryPaths", [String: String].self) ?? [:]
        modelList = load("models", [ModelPin].self) ?? []
        disabledProviders = load("disabledProviders", [String].self) ?? []
        preferences = load("preferences", [String: ModelPreference].self) ?? [:]
        lastModels = load("lastModels", [String: String].self) ?? [:]
        lastEfforts = load("lastEfforts", [String: String].self) ?? [:]
        cachedCatalogs = load("modelCatalogs", [String: [ModelOption]].self) ?? [:]
    }
    private func store<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: "assistant." + key) }
    }
    /// The most models the composer's picker holds.
    public static let modelListLimit = 15

    /// The chosen models whose provider is switched on. The others keep their place in `modelList`.
    public var enabledModelList: [ModelPin] { modelList.filter { isEnabled($0.provider) } }

    public func addToModelList(_ pin: ModelPin) {
        guard !modelList.contains(pin), enabledModelList.count < Self.modelListLimit else { return }
        modelList.append(pin)
    }

    public func removeFromModelList(_ pin: ModelPin) {
        modelList.removeAll { $0 == pin }
    }

    /// Moves `pin` to sit right before or after `target`; returns whether the list changed.
    @discardableResult
    public func moveModel(_ pin: ModelPin, to target: ModelPin, placeAfter: Bool) -> Bool {
        guard pin != target,
            let from = modelList.firstIndex(of: pin),
            let to = modelList.firstIndex(of: target)
        else { return false }
        var dest = to + (placeAfter ? 1 : 0)
        if from < dest { dest -= 1 }
        guard from != dest else { return false }
        let moved = modelList.remove(at: from)
        modelList.insert(moved, at: dest)
        return true
    }

    public func preference(for provider: ProviderKind, model: String?) -> ModelPreference {
        guard let model else { return ModelPreference() }
        return preferences[ModelPin(provider: provider, modelID: model).id] ?? ModelPreference()
    }
    public func setPreference(_ preference: ModelPreference, for provider: ProviderKind, model: String) {
        preferences[ModelPin(provider: provider, modelID: model).id] = preference
    }
    public func remember(model: String?, effort: String?, for provider: ProviderKind) {
        lastModels[provider.rawValue] = model
        lastEfforts[provider.rawValue] = effort
    }
    public func lastModel(for provider: ProviderKind) -> String? { lastModels[provider.rawValue] }
    public func lastEffort(for provider: ProviderKind) -> String? { lastEfforts[provider.rawValue] }
    public func permission(for toolName: String) -> ToolPermission {
        let bareName = AssistantToolPolicy.bareToolName(toolName)
        return toolPermissions[toolName] ?? toolPermissions[bareName] ?? .defaultPermission(for: bareName)
    }
    public func setPermission(_ permission: ToolPermission, for toolName: String) {
        toolPermissions[toolName] = permission
    }
    public func cachedCatalog(for provider: ProviderKind) -> [ModelOption]? {
        cachedCatalogs[provider.rawValue]
    }
    public func rememberCatalog(_ models: [ModelOption], for provider: ProviderKind) {
        guard !models.isEmpty else { return }
        cachedCatalogs[provider.rawValue] = models
    }
    func hasAPIKey(for provider: ProviderKind) -> Bool { false }
    func apiKey(for provider: ProviderKind) -> String { "" }
    public func isEnabled(_ provider: ProviderKind) -> Bool { !disabledProviders.contains(provider.rawValue) }
    /// Switches a provider on or off. The default moves to one that is on, while there is any.
    public func setEnabled(_ enabled: Bool, for provider: ProviderKind) {
        guard enabled != isEnabled(provider) else { return }
        if enabled {
            disabledProviders.removeAll { $0 == provider.rawValue }
        } else {
            disabledProviders.append(provider.rawValue)
        }
        if !isEnabled(defaultProvider), let first = ProviderKind.allCases.first(where: { isEnabled($0) }) {
            defaultProvider = first
        }
    }
    public func binaryPath(for provider: ProviderKind) -> String { binaryPaths[provider.rawValue] ?? "" }
    public func setBinaryPath(_ path: String, for provider: ProviderKind) { binaryPaths[provider.rawValue] = path }
}
typealias AppSettings = AssistantSettings
