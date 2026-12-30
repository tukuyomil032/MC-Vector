// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    extension CaptureState {
        /// PLAYGROUND-<part>[-option…]: the UI Playground on one part, in front of
        /// the main window. Options, in any order: light (dark otherwise),
        /// macos15. The assistant part also takes its sample's page (mark, cards,
        /// settings…).
        @MainActor
        static func showPlayground(_ id: String) async {
            let words = id.dropFirst("PLAYGROUND-".count).split(separator: "-").map(String.init)
            guard let name = words.first, let part = PlaygroundPart(rawValue: name) else {
                signal("[capture] unknown playground part: \(id)")
                return
            }
            let options = Set(words.dropFirst())
            // Every capture starts from the default toolbars: a drag capture
            // saves its layout, and the next one would start from it.
            UserDefaults.standard.removeObject(forKey: "playground.files.toolbar.layout")
            var preset = PlaygroundWindow.CapturePreset(
                part: part, fallback: options.contains("macos15"),
                isDark: !options.contains("light"))
            applyVariants(options, to: &preset)
            PlaygroundWindow.capturePreset = preset
            let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            NotificationCenter.default.post(name: .openPlayground, object: nil)
            try? await Task.sleep(for: .milliseconds(1200))
            guard
                let playground = NSApp.windows.first(where: { window in
                    let identifier = window.identifier?.rawValue ?? ""
                    return window.isVisible && window !== main && identifier.hasPrefix(PlaygroundWindow.windowID)
                        && !identifier.hasPrefix(FilesSampleWindow.windowID)
                })
            else {
                signal("[capture] UI Playground did not open")
                return
            }
            main?.orderOut(nil)
            NSApp.activate()
            guard part == .filesWindow else {
                playground.makeKeyAndOrderFront(nil)
                // "cardclick": opens the server card's popover (app-wide motion page).
                if options.contains("cardclick") { Task { await clickServerCard(in: playground, id: id) } }
                if options.contains("keys") { Task { await walkWhatsNewByKeys() } }
                if options.contains("clicks") { Task { await walkWhatsNewByClicks() } }
                return
            }
            // The Files sample is in its own window.
            try? await Task.sleep(for: .milliseconds(800))
            if let sample = NSApp.windows.first(where: {
                $0.isVisible && $0.identifier?.rawValue.hasPrefix(FilesSampleWindow.windowID) == true
            }) {
                playground.orderOut(nil)
                sample.makeKeyAndOrderFront(nil)
                // w<points>: the window's width, to see the toolbars fold and overflow.
                if let width = options.compactMap({ $0.hasPrefix("w") ? Double($0.dropFirst()) : nil }).first {
                    // "drag" narrows in 20 pt steps, as a hand dragging the edge would.
                    if options.contains("drag") {
                        var step = sample.contentLayoutRect.width
                        while step - 20 > width {
                            step -= 20
                            sample.setContentSize(NSSize(width: step, height: sample.contentLayoutRect.height))
                            try? await Task.sleep(for: .milliseconds(60))
                        }
                    }
                    sample.setContentSize(NSSize(width: width, height: sample.contentLayoutRect.height))
                    try? await Task.sleep(for: .milliseconds(400))
                    // Which toolbar items macOS shows, and how wide (the rest are in its »).
                    if let toolbar = sample.toolbar {
                        let shown = toolbar.visibleItems?.map {
                            "\($0.itemIdentifier.rawValue):\(Int($0.view?.frame.width ?? -1))"
                        }
                        let all = toolbar.items.map {
                            // minSize is deprecated (macOS 12) and SwiftUI items do not set it.
                            "w=\(Int($0.view?.frame.width ?? -1)) fit=\(Int($0.view?.fittingSize.width ?? -1))"
                        }
                        GlassDebug.log(
                            "capture.toolbar",
                            "window=\(width) items=\(toolbar.items.count) visible=\(shown ?? []) all=\(all)")
                    }
                }
                // "customize" opens Customize Toolbar…, which used to crash.
                if options.contains("customize") {
                    try? await Task.sleep(for: .milliseconds(400))
                    FilesSampleWindow.model.isCustomizingToolbar = true
                    try? await Task.sleep(for: .milliseconds(800))
                }
                if GlassDebug.sink != nil,
                    let action = [
                        "clickmenu", "rightclick", "dragedit", "menuedit", "presshold", "editpress", "sheetdrag",
                        "edgedrop", "editmotion",
                    ]
                    .first(where: options.contains)
                {
                    Task { await captureFilesToolbar(action, in: sample, id: id) }
                }
            } else {
                signal("[capture] Files sample window did not open")
            }
        }

        /// Candidate names in the state id (for example
        /// PLAYGROUND-palette-sheet) pick those candidates.
        @MainActor
        private static func applyVariants(_ words: Set<String>, to preset: inout PlaygroundWindow.CapturePreset) {
            for word in words {
                if let variant = PaletteVariant(rawValue: word) { preset.palette = variant }
                if preset.part == .assistant, let part = AssistantSample.Part(rawValue: word) {
                    AssistantSample.capturePart = part
                }
                if preset.part == .whatsNew, word == "open" { preset.opensWhatsNew = true }
                if word == "still" { preset.reducesMotion = true }
                applyMotion(word, to: &preset)
            }
        }

        /// autoplay starts the app-wide motion autoplay.
        @MainActor
        private static func applyMotion(_ word: String, to preset: inout PlaygroundWindow.CapturePreset) {
            if word == "autoplay" { preset.autoplay = true }
        }
    }
#endif
