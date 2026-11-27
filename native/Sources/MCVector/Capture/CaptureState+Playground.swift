// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import SwiftUI

    extension CaptureState {
        /// PLAYGROUND-<part>[-option…]: the UI Playground on one part, in front of
        /// the main window. Options, in any order: light (dark otherwise),
        /// macos15, simple (SF Symbol icons; colored otherwise) and small (20 pt
        /// icons). The morphing bar opens with several items selected.
        @MainActor
        static func showPlayground(_ id: String) async {
            let words = id.dropFirst("PLAYGROUND-".count).split(separator: "-").map(String.init)
            guard let name = words.first, let part = PlaygroundPart(rawValue: name) else {
                signal("[capture] unknown playground part: \(id)")
                return
            }
            let options = Set(words.dropFirst())
            var preset = PlaygroundWindow.CapturePreset(
                part: part, fallback: options.contains("macos15"), selection: .many,
                isDark: !options.contains("light"))
            applyVariants(options, to: &preset)
            PlaygroundWindow.capturePreset = preset
            let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            NotificationCenter.default.post(name: .openPlayground, object: nil)
            try? await Task.sleep(for: .milliseconds(1200))
            guard
                let playground = NSApp.windows.first(where: {
                    $0.isVisible && $0 !== main && $0.identifier?.rawValue.hasPrefix(PlaygroundWindow.windowID) == true
                        && $0.identifier?.rawValue.hasPrefix(FilesSampleWindow.windowID) == false
                })
            else {
                signal("[capture] UI Playground did not open")
                return
            }
            main?.orderOut(nil)
            NSApp.activate()
            guard part == .filesWindow else {
                playground.makeKeyAndOrderFront(nil)
                // "click": real mouse clicks while capture.sh records (CAPTURE_RECORD).
                if options.contains("click") { Task { await clickSegmentEnds(in: playground, id: id) } }
                return
            }
            // The Files toolbar candidates are in their own window.
            try? await Task.sleep(for: .milliseconds(800))
            if let sample = NSApp.windows.first(where: {
                $0.isVisible && $0.identifier?.rawValue.hasPrefix(FilesSampleWindow.windowID) == true
            }) {
                playground.orderOut(nil)
                sample.makeKeyAndOrderFront(nil)
                // "customize" opens Customize Toolbar…, which used to crash.
                if options.contains("customize") {
                    try? await Task.sleep(for: .milliseconds(400))
                    if PlaygroundFilesState.shared.toolbar == .own {
                        PlaygroundFilesState.shared.ownCustomizeRequest += 1
                    } else {
                        sample.toolbar?.runCustomizationPalette(nil)
                    }
                    try? await Task.sleep(for: .milliseconds(800))
                    check("customize sheet", sample.attachedSheet != nil)
                }
            } else {
                signal("[capture] Files sample window did not open")
            }
        }

        /// Candidate names in the state id (for example
        /// PLAYGROUND-filesWindow-compact-hover-pathBar-one) pick those candidates.
        @MainActor
        private static func applyVariants(_ words: Set<String>, to preset: inout PlaygroundWindow.CapturePreset) {
            let files = PlaygroundFilesState.shared
            files.isDark = preset.isDark
            for word in words {
                if let variant = ToolbarVariant(rawValue: word) { files.toolbar = variant }
                if let variant = SearchVariant(rawValue: word) { files.search = variant }
                if let variant = PathVariant(rawValue: word) { files.path = variant }
                if let variant = FinderIconVariant(rawValue: word) { files.finderIcon = variant }
                if let selection = PlaygroundState.Selection(rawValue: word) {
                    files.selection = selection
                    preset.selection = selection
                }
                if let variant = PaletteVariant(rawValue: word) { preset.palette = variant }
                if let variant = PluginsHeaderVariant(rawValue: word) { preset.pluginsHeader = variant }
                if let variant = PressVariant(rawValue: word) { preset.press = variant }
                if let variant = MeltVariant(rawValue: word) { preset.melt = variant }
                applyMotion(word, to: &preset)
            }
        }

        /// autoplay starts the Glass Motion autoplay; hold<id> holds that Files
        /// button dragged 200 pt right (for measuring the stretch).
        @MainActor
        private static func applyMotion(_ word: String, to preset: inout PlaygroundWindow.CapturePreset) {
            if word == "simple" { preset.iconStyle = .simple }
            if word == "small" { preset.iconSize = 20 }
            if word == "autoplay" { preset.autoplay = true }
            if word.hasPrefix("hold"), word.count > 4 { preset.hold = String(word.dropFirst(4)) }
        }
    }
#endif
