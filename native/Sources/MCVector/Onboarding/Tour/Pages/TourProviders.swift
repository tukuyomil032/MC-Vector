// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import GlassKit
import SwiftUI

/// The AIs the assistant can use, side by side. A press switches one on or off; on the next page
/// only the chosen ones stay, and a press opens its models.
struct TourProviders: View {
    let preferences: TourPreferences
    let choosesModels: Bool

    /// The CLIs that were looked for: whether this Mac has them.
    @State private var isInstalled: [ProviderKind: Bool] = [:]
    @State private var opened: ProviderKind?

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            ForEach(ProviderKind.allCases) { provider in
                if !choosesModels || preferences.uses(provider) {
                    choice(provider)
                        .transition(.scale(scale: 0.5).combined(with: .opacity).combined(with: .offset(y: 30)))
                }
            }
        }
        .task {
            preferences.assistant.providers.refreshOnDeviceAvailability()
            for provider in ProviderKind.allCases where provider.usesExecutable {
                let found = await preferences.assistant.providers.resolvedExecutable(for: provider)
                withAnimation(Motion.snappy) { isInstalled[provider] = found != nil }
                if found != nil { await preferences.assistant.providers.loadCatalog(provider) }
            }
        }
    }

    /// The name people know, not the CLI's.
    static func name(_ provider: ProviderKind) -> String {
        provider == .codex ? "ChatGPT" : provider.displayName
    }

    private static func command(_ provider: ProviderKind) -> String {
        provider == .claude ? "Claude Code" : provider.displayName
    }

    private func choice(_ provider: ProviderKind) -> some View {
        let isOn = preferences.uses(provider)
        let canChoose = preferences.canChoose(provider)
        return VStack(spacing: 14) {
            Button {
                if choosesModels {
                    opened = provider
                } else {
                    withAnimation(Motion.snappy) { preferences.toggle(provider) }
                }
            } label: {
                TourIconTilt(size: 92) { ProviderIcon(provider: provider, size: 92) }
                    .saturation(isOn ? 1 : 0)
                    .opacity(isOn ? 1 : 0.4)
                    .overlay(alignment: .bottomTrailing) { TourPickedBadge(isPicked: isOn && !choosesModels) }
                    .frame(width: 150, height: 150)
                    .contentShape(.rect)
            }
            .buttonStyle(TourLiftStyle())
            .disabled(!canChoose)
            .popover(
                isPresented: Binding(get: { opened == provider }, set: { if !$0 { opened = nil } }),
                arrowEdge: .bottom
            ) {
                TourModelPicker(provider: provider)
                    // A popover is a window of its own and does not get these from the page.
                    .environment(preferences.assistant)
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel(Self.name(provider))
            .accessibilityAddTraits(isOn && !choosesModels ? .isSelected : [])
            VStack(spacing: 5) {
                Text(verbatim: Self.name(provider))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(isOn ? 1 : 0.6))
                detail(provider, canChoose: canChoose)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.56))
                    .multilineTextAlignment(.center)
                    .frame(width: 190, height: 34, alignment: .top)
            }
        }
        .frame(width: 200)
    }

    @ViewBuilder
    private func detail(_ provider: ProviderKind, canChoose: Bool) -> some View {
        if choosesModels {
            Button {
                opened = provider
            } label: {
                Label(L10n.t("onboarding.tour.models.choose"), systemImage: "chevron.down")
                    .labelStyle(TourTrailingIcon())
            }
            .buttonStyle(.plain)
        } else if let availability = preferences.assistant.providers.status(provider).onDeviceAvailability {
            Text(L10n.optional(availability.localizationKey) ?? availability.defaultMessage)
        } else if let isInstalled = isInstalled[provider] {
            if isInstalled {
                Text(L10n.t("onboarding.tour.providers.found", ["name": Self.command(provider)]))
            } else {
                VStack(spacing: 2) {
                    Text(L10n.t("onboarding.tour.providers.missing", ["name": Self.command(provider)]))
                    if let url = provider.installURL {
                        Link(
                            L10n.t("native.assistant.settings.install.get", ["name": Self.command(provider)]),
                            destination: url
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }
        } else {
            Text(L10n.t("native.assistant.settings.checking"))
        }
    }
}

private struct TourTrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// An AI's models: a press puts one on the list or takes it off, and the card above sets how
/// deeply the last pressed one thinks.
struct TourModelPicker: View {
    let provider: ProviderKind
    @Environment(AssistantModel.self) private var assistant
    @State private var shown: String?

    var body: some View {
        let models = assistant.providers.models(for: provider)
        let current = shown.flatMap { id in models.first { $0.id == id } } ?? models.first
        VStack(spacing: 0) {
            if let current, !current.efforts.isEmpty {
                ModelEffortEditor(pin: ModelPin(provider: provider, modelID: current.id))
                Divider()
            }
            ScrollView {
                VStack(spacing: 2) { ForEach(models) { row($0, isShown: $0.id == current?.id) } }
                    .padding(8)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The last row is cut in half, which shows that there is more.
            .scrollIndicators(.never)
            .frame(height: min(CGFloat(models.count) * 38 + 14, 252))
        }
        .frame(width: 330)
        // The headline right behind the glass would be read through the list.
        .background { Color(red: 0.07, green: 0.08, blue: 0.13).opacity(0.86).ignoresSafeArea() }
        .onAppear {
            shown = assistant.settings.modelList.first { $0.provider == provider }?.modelID
        }
    }

    private func row(_ option: ModelOption, isShown: Bool) -> some View {
        let pin = ModelPin(provider: provider, modelID: option.id)
        let isPicked = assistant.settings.modelList.contains(pin)
        return Button {
            withAnimation(Motion.snappy) {
                shown = option.id
                if isPicked {
                    assistant.settings.removeFromModelList(pin)
                } else {
                    assistant.settings.addToModelList(pin)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isPicked ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: option.shortName).font(.system(size: 13, weight: isPicked ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(.primary.opacity(isShown ? 0.09 : 0), in: .rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// The chosen models in the order the assistant's menu lists them; dragging one changes it.
struct TourModelOrder: View {
    let preferences: TourPreferences
    @State private var dragged: ModelPin?
    /// How far the grabbed one is from the place it has now.
    @State private var offset: CGFloat = 0
    /// How far the row had moved under the hand when it last took a new place.
    @State private var settled: CGFloat = 0

    private static let width: CGFloat = 158
    private static let gap: CGFloat = 10

    /// How many places a drag this far moves it: one as soon as it covers half of its neighbor.
    static func places(for distance: CGFloat) -> Int { Int((distance / (width + gap)).rounded()) }

    var body: some View {
        let pins = preferences.assistant.settings.enabledModelList.filter { preferences.uses($0.provider) }
        TourSetting(title: L10n.t("onboarding.tour.models.order")) {
            if pins.isEmpty {
                Text(L10n.t("onboarding.tour.models.all"))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.66))
                    .frame(height: 44)
                    .transition(.opacity)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Self.gap) {
                        ForEach(Array(pins.enumerated()), id: \.element) { index, pin in
                            chip(pin, number: index + 1)
                                .offset(x: dragged == pin ? offset : 0)
                                .zIndex(dragged == pin ? 1 : 0)
                                .gesture(drag(pin, in: pins))
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                                .accessibilityAction(named: L10n.t("onboarding.tour.models.earlier")) {
                                    if index > 0 { move(pin, to: pins[index - 1], after: false) }
                                }
                                .accessibilityAction(named: L10n.t("onboarding.tour.models.later")) {
                                    if index + 1 < pins.count { move(pin, to: pins[index + 1], after: true) }
                                }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: min(CGFloat(pins.count) * (Self.width + Self.gap) + 8, 846))
            }
        }
    }

    private func chip(_ pin: ModelPin, number: Int) -> some View {
        let option = preferences.assistant.providers.model(pin.modelID, for: pin.provider)
        let effort = preferences.assistant.settings.preference(for: pin.provider, model: pin.modelID).effort
        let level = option.flatMap { $0.efforts.isEmpty ? nil : effort ?? $0.defaultEffort }
        return HStack(spacing: 9) {
            Text(verbatim: "\(number)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
                .contentTransition(.numericText(value: Double(number)))
            ProviderIcon(provider: pin.provider, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: option?.shortName ?? pin.modelID).font(.system(size: 13, weight: .semibold))
                if let level {
                    Text(verbatim: ModelOption.effortTitle(level))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.56))
                        .contentTransition(.opacity)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(width: Self.width, height: 46)
        .background(
            .white.opacity(dragged == pin ? 0.2 : 0.1), in: .rect(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .scaleEffect(dragged == pin ? 1.05 : 1)
        .shadow(color: .black.opacity(dragged == pin ? 0.4 : 0), radius: 12, y: 6)
        .contentShape(.rect)
        .pointerStyle(dragged == pin ? .grabActive : .grabIdle)
        .accessibilityElement(children: .combine)
    }

    private func drag(_ pin: ModelPin, in pins: [ModelPin]) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                if dragged != pin {
                    settled = 0
                    withAnimation(Motion.snappy) { dragged = pin }
                }
                offset = value.translation.width - settled
                let order = preferences.assistant.settings.enabledModelList.filter { preferences.uses($0.provider) }
                guard let index = order.firstIndex(of: pin) else { return }
                let target = min(max(index + Self.places(for: offset), 0), order.count - 1)
                guard target != index else { return }
                let step = CGFloat(target - index) * (Self.width + Self.gap)
                settled += step
                move(pin, to: order[target], after: target > index)
                offset -= step
            }
            .onEnded { _ in
                withAnimation(.spring(duration: 0.35, bounce: 0.2)) {
                    dragged = nil
                    offset = 0
                }
            }
    }

    private func move(_ pin: ModelPin, to neighbor: ModelPin, after: Bool) {
        withAnimation(.spring(duration: 0.3, bounce: 0.15)) {
            _ = preferences.assistant.settings.moveModel(pin, to: neighbor, placeAfter: after)
        }
    }
}
