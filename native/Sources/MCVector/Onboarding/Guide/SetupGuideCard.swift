// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// What the guide's card says and offers at one step.
struct GuideCardContent: Equatable {
    enum Action: Equatable {
        case goOn, startServer, end
    }

    let step: SetupGuide.Step
    var titleKey = ""
    var textKey = ""
    /// The button that leads on; nil while something in the app is to be pressed instead.
    var action: Action?
    var actionKey = ""
    /// Shown with a copy button.
    var address: String?
    /// Something runs by itself.
    var isWaiting = false

    /// nil where the app itself says enough. `canPressStart`: the toolbar's Start button is in reach.
    init?(step: SetupGuide.Step, canPressStart: Bool, address: String) {
        guard let name = step.name else { return nil }
        self.step = step
        titleKey = "onboarding.guide.\(name).title"
        textKey = "onboarding.guide.\(name).text"
        switch step {
        case .manualJar: (action, actionKey) = (.goOn, "onboarding.guide.manualJar.action")
        case .start where !canPressStart:
            textKey = "onboarding.guide.start.textWithoutToolbar"
            (action, actionKey) = (.startServer, "server.actions.start")
        case .crashed: (action, actionKey) = (.startServer, "onboarding.guide.crashed.action")
        case .done: (action, actionKey) = (.goOn, "onboarding.guide.done.action")
        case .join:
            (action, actionKey) = (.end, "onboarding.guide.finish")
            self.address = address
        case .downloadingJava, .booting: isWaiting = true
        default: break
        }
    }

    /// Finish and "End This Guide" would be the same button on the last card.
    var canEnd: Bool { step != .join }
    /// Once the server runs, leaving is finishing.
    var endKey: String { step == .done ? "onboarding.guide.finish" : "onboarding.guide.end" }
}

struct SetupGuideCard: View {
    static let width: CGFloat = 290

    let content: GuideCardContent
    let perform: (GuideCardContent.Action) -> Void
    @State private var copied = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if content.isWaiting { ProgressView().controlSize(.small) }
                Text(L10n.t(content.titleKey)).font(.headline).accessibilityAddTraits(.isHeader)
            }
            Text(L10n.t(content.textKey))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let address = content.address { addressRow(address) }
            HStack {
                if content.canEnd {
                    Button(L10n.t(content.endKey)) { perform(.end) }
                        .buttonStyle(.plain)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let action = content.action {
                    Button(L10n.t(content.actionKey)) { perform(action) }.buttonStyle(GuideButtonStyle())
                }
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        // Solid: the card's window is clear, so glass would have nothing behind it to show.
        .background(Color(nsColor: .windowBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.12)))
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }

    private func addressRow(_ address: String) -> some View {
        HStack {
            Text(verbatim: address).font(.body.monospaced())
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
                copied = true
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(L10n.t("dashboard.stats.copyAddress"))
            .accessibilityLabel(L10n.t("dashboard.stats.copyAddress"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
    }
}

/// The app's prominent button, drawn by hand: macOS makes its own gray in a window that is not
/// the key one, and the card's never is.
private struct GuideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.accentColor, in: .capsule)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.95 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

/// Where the card goes, in top-left coordinates.
enum GuideCardPlacement {
    /// Without a hole the card stays above the console's command field.
    static let bottomRoom: CGFloat = 84

    /// Beside, below, above or left of the hole, where it fits; the bottom middle of `window` without one.
    static func origin(of card: CGSize, around hole: CGRect?, in bounds: CGRect, window: CGRect) -> CGPoint {
        let gap: CGFloat = 14
        let inside = bounds.insetBy(dx: 10, dy: 10)
        guard let hole else {
            return clamp(
                CGPoint(x: window.midX - card.width / 2, y: window.maxY - card.height - bottomRoom), card, in: inside)
        }
        let candidates = [
            CGPoint(x: hole.maxX + gap, y: hole.midY - card.height / 2),
            CGPoint(x: hole.midX - card.width / 2, y: hole.maxY + gap),
            CGPoint(x: hole.midX - card.width / 2, y: hole.minY - gap - card.height),
            CGPoint(x: hole.minX - gap - card.width, y: hole.midY - card.height / 2),
        ]
        // Moved into the bounds, a place counts as long as it leaves the hole free.
        let moved = candidates.map { clamp($0, card, in: inside) }
        return moved.first { !CGRect(origin: $0, size: card).intersects(hole) } ?? moved[1]
    }

    private static func clamp(_ origin: CGPoint, _ card: CGSize, in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: max(min(origin.x, bounds.maxX - card.width), bounds.minX),
            y: max(min(origin.y, bounds.maxY - card.height), bounds.minY))
    }
}
