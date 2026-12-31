// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
//
// Modified by MC-Vector: this is TourSlideshowView of TourKit 1.0.0
// (https://github.com/rampatra/TourKit), Copyright (c) 2026 Ram Patra, MIT License; the license
// is in Resources/ThirdPartyNotices.txt. It shows recordings instead of pictures, says which
// version the features are from, links to all changes and follows Reduce Motion.

import GlassKit
import SwiftUI

/// The features of a version, one at a time. Always dark, as the recordings are.
struct WhatsNewCard: View {
    let version: String
    let items: [WhatsNewItem]
    let changes: URL?
    /// After the last feature, or whenever the person has seen enough.
    let onClose: () -> Void
    @State private var pager: WhatsNewPager

    static let width: CGFloat = 760
    /// With the words below, the card fits the space a 1024 × 768 screen leaves.
    static let filmHeight: CGFloat = 446
    /// The recordings are a little taller than the space for them: the rest is cut off at the
    /// bottom, where they fade anyway, so that the toolbar at their top stays whole.
    static let recordingHeight = (width * TourLayout.film.height / TourLayout.film.width).rounded()
    static let shade = Color(white: 0.10)

    init(version: String, items: [WhatsNewItem], changes: URL?, onClose: @escaping () -> Void) {
        self.version = version
        self.items = items
        self.changes = changes
        self.onClose = onClose
        _pager = State(initialValue: WhatsNewPager(count: items.count))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 0) {
            film
            WhatsNewPanel(
                version: version, item: items[pager.index], isLast: pager.isLast, changes: changes, onContinue: advance)
        }
        .frame(width: Self.width)
        .background(Self.shade)
        .clipShape(shape)
        .overlay { shape.stroke(.white.opacity(0.10), lineWidth: 1) }
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.25), value: pager)
    }

    private var film: some View {
        ZStack(alignment: .top) {
            recording
            // Only its lower edge melts into the words' part.
            LinearGradient(colors: [Self.shade.opacity(0), Self.shade], startPoint: .top, endPoint: .bottom)
                .frame(height: 84)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)

            WhatsNewDots(count: pager.count, index: pager.index)
                .padding(.bottom, 12)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)

            HStack {
                iconButton("chevron.left", label: L10n.t("whatsNew.back")) { pager.goBack() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .opacity(pager.isFirst ? 0 : 1)
                    .disabled(pager.isFirst)
                    .accessibilityHidden(pager.isFirst)
                Spacer()
                iconButton("checkmark", label: L10n.t("whatsNew.close"), action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
        }
        .frame(width: Self.width, height: Self.filmHeight)
        .clipped()
    }

    /// Only the picture changes from page to page; its frame stays.
    private var recording: some View {
        ZStack {
            Group {
                if Motion.isReduced {
                    TourVideo(url: items[pager.index].video, isPlaying: false)
                } else {
                    WhatsNewVideo(url: items[pager.index].video)
                }
            }
            .id(pager.index)
            .transition(.opacity)
        }
        .frame(width: Self.width, height: Self.recordingHeight)
        .frame(height: Self.filmHeight, alignment: .top)
        .accessibilityHidden(true)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background {
                    Circle()
                        .fill(Color(white: 0.2))
                        .overlay { Circle().stroke(.white.opacity(0.32), lineWidth: 0.5) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func advance() {
        if !pager.advance() { onClose() }
    }
}

/// The words below a recording. The window is as tall as the tallest of them needs.
struct WhatsNewPanel: View {
    let version: String
    let item: WhatsNewItem
    let isLast: Bool
    let changes: URL?
    var onContinue: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            Text(L10n.t("whatsNew.heading", ["version": version]))
                .font(.callout.weight(.medium))
                .foregroundStyle(Color(red: 0.36, green: 0.70, blue: 1))
            VStack(spacing: 6) {
                Text(item.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(item.text)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.70))
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            .id(item.id)
            .transition(.opacity)
            Spacer(minLength: 24)
            Button(action: onContinue) {
                Text(isLast ? L10n.t("whatsNew.finish") : L10n.t("whatsNew.continue"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 220, height: 42)
                    .background {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.10, green: 0.60, blue: 1),
                                        Color(red: 0.04, green: 0.46, blue: 0.96),
                                    ], startPoint: .top, endPoint: .bottom))
                    }
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            if let changes {
                Link(L10n.t("whatsNew.allChanges"), destination: changes)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 12)
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 10)
        .padding(.bottom, 20)
        .frame(width: WhatsNewCard.width)
    }
}

/// How many features there are, and which one is shown.
private struct WhatsNewDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { dot in
                Capsule(style: .continuous)
                    .fill(.white.opacity(dot == index ? 0.95 : 0.32))
                    .frame(width: dot == index ? 24 : 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("whatsNew.page", ["page": index + 1, "count": count]))
    }
}
