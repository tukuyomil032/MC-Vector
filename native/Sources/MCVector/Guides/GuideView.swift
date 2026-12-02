// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import SwiftUI

/// A setup guide page (React ProxyHelpView / NgrokGuideView): Back, the
/// introduction, three summary cards, a checklist and the numbered steps.
struct GuideView: View {
    let guide: Guide

    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(\.openURL) private var openURL
    /// The cards rise in one after another the first time the page shows.
    @State private var isShown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    app.returnToPreviousView()
                } label: {
                    Label(L10n.t("common.back"), systemImage: "arrow.left")
                }
                .buttonStyle(.borderless)
                Text(guide.introKeys.map { L10n.t($0) }.joined(separator: " "))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .appear(isShown, order: 0)
                EqualColumns(spacing: 14) {
                    ForEach(Array(guide.summaries.enumerated()), id: \.offset) { index, summary in
                        SummaryCard(summary: summary).appear(isShown, order: 1 + index)
                    }
                }
                GuideCard(title: L10n.t(guide.checklistTitleKey)) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(guide.checklistKeys, id: \.self) { key in
                            Label {
                                Text(L10n.t(key))
                            } icon: {
                                Image(systemName: "checkmark").foregroundStyle(.green)
                            }
                        }
                    }
                }
                .appear(isShown, order: 4)
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                    GuideCard(title: "\(L10n.t(step.badgeKey)) · \(L10n.t(step.titleKey))") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(step.blocks.enumerated()), id: \.offset) { _, block in
                                blockView(block)
                            }
                        }
                    }
                    .appear(isShown, order: 5 + index)
                }
                if let doneKey = guide.doneKey {
                    GuideTip(text: L10n.t(doneKey), tone: .success).appear(isShown, order: 5 + guide.steps.count)
                }
            }
            .frame(maxWidth: 1_000, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .onAppear { isShown = true }
    }

    @ViewBuilder
    private func blockView(_ block: Guide.Block) -> some View {
        switch block {
        case .text(let key):
            Text(L10n.t(key)).fixedSize(horizontal: false, vertical: true)
        case .item(let title, let notes):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t(title)).fontWeight(.semibold)
                ForEach(notes, id: \.self) { note in
                    Text(L10n.t(note)).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .note(let key):
            Text(L10n.t(key)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .code(let code, let filename):
            GuideCodeBlock(code: code, filename: filename.text)
        case .links(let links):
            HStack(spacing: 10) {
                ForEach(links, id: \.url) { link in
                    linkButton(link)
                }
            }
        case .tip(let key, let tone):
            GuideTip(text: L10n.t(key), tone: tone)
        }
    }

    @ViewBuilder
    private func linkButton(_ link: Guide.Link) -> some View {
        let button = Button {
            open(link.url)
        } label: {
            Label(L10n.t(link.titleKey), systemImage: "arrow.up.forward.square")
                .labelStyle(TrailingIconLabelStyle())
        }
        .controlSize(.large)
        if link.isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    /// Opens an allowed link in the browser; anything else, or a link the
    /// system cannot open, shows the guide's failure toast.
    private func open(_ string: String) {
        guard Guide.isAllowed(string), let url = URL(string: string) else {
            feedback.toast(.error, L10n.t(guide.linkFailedKey))
            return
        }
        openURL(url) { accepted in
            if !accepted { feedback.toast(.error, L10n.t(guide.linkFailedKey)) }
        }
    }
}

// MARK: Pieces

/// A guide card: a titled, rounded, hairline-bordered surface.
private struct GuideCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
    }
}

private struct SummaryCard: View {
    let summary: Guide.Summary

    var body: some View {
        GuideCard(title: L10n.t(summary.titleKey)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(summary.value.text).font(.title2.weight(.semibold))
                Text(L10n.t(summary.noteKey)).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// React Alert: an icon and one line on a tinted band.
struct GuideTip: View {
    let text: String
    let tone: Guide.Tone

    private var symbol: String {
        switch tone {
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle"
        case .success: "checkmark.circle"
        }
    }

    private var tint: Color {
        switch tone {
        case .info: .blue
        case .warning: .orange
        case .success: .green
        }
    }

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.25)))
    }
}

/// React CodeBlock: a file name, a Copy button, and the code in monospace.
struct GuideCodeBlock: View {
    let code: String
    let filename: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(filename, systemImage: "doc.text").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    withAnimation(Motion.snappy) { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        withAnimation(Motion.snappy) { copied = false }
                    }
                } label: {
                    Label(
                        L10n.t(copied ? "arcUi.copy.copied" : "arcUi.codeBlock.copyCode"),
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            Text(code)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator))
    }
}

/// Title first, then the icon (the external-link arrow after the text).
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
        }
    }
}

extension View {
    /// Rises and fades in after the ones before it, once `isShown` turns true.
    fileprivate func appear(_ isShown: Bool, order: Int) -> some View {
        opacity(isShown ? 1 : 0)
            .offset(y: isShown ? 0 : 10)
            .animation(Motion.standard.delay(Double(order) * 0.04), value: isShown)
    }
}

/// The Proxy Network setup guide (React ProxyHelpView).
struct ProxyHelpView: View {
    static let guide = Guide.proxy
    var body: some View { GuideView(guide: Self.guide) }
}

/// The ngrok setup guide (React NgrokGuideView).
struct NgrokGuideView: View {
    static let guide = Guide.ngrok
    var body: some View { GuideView(guide: Self.guide) }
}
