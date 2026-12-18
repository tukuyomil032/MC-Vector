// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    extension CaptureState {
        /// PLAYGROUND-<part>[-option…]: the UI Playground on one part, in front of
        /// the main window. Options, in any order: light (dark otherwise),
        /// macos15, simple (SF Symbol icons; colored otherwise) and small (20 pt
        /// icons). The morphing bar opens with several items selected. The
        /// assistant part also takes its sample's page (mark, cards, settings…).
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
            for key in ["playground.finderToolbar.own", "playground.files.ownBar"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            var preset = PlaygroundWindow.CapturePreset(
                part: part, fallback: options.contains("macos15"), selection: .many,
                isDark: !options.contains("light"))
            applyVariants(options, to: &preset)
            PlaygroundWindow.capturePreset = preset
            let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            NotificationCenter.default.post(name: .openPlayground, object: nil)
            try? await Task.sleep(for: .milliseconds(1200))
            let sampleIDs = [FilesSampleWindow.windowID, FinderToolbarSampleWindow.windowID]
            guard
                let playground = NSApp.windows.first(where: { window in
                    let identifier = window.identifier?.rawValue ?? ""
                    return window.isVisible && window !== main && identifier.hasPrefix(PlaygroundWindow.windowID)
                        && !sampleIDs.contains { identifier.hasPrefix($0) }
                })
            else {
                signal("[capture] UI Playground did not open")
                return
            }
            main?.orderOut(nil)
            NSApp.activate()
            let sampleID: String? =
                switch part {
                case .filesWindow: FilesSampleWindow.windowID
                case .finderToolbar: FinderToolbarSampleWindow.windowID
                default: nil
                }
            guard let sampleID else {
                playground.makeKeyAndOrderFront(nil)
                // "click": real mouse clicks while capture.sh records (CAPTURE_RECORD).
                if options.contains("click") { Task { await clickSegmentEnds(in: playground, id: id) } }
                // "dentdrag": real drags onto a folder and a crumb (breadcrumbs page).
                if options.contains("dentdrag") { Task { await dragOntoCrumbs(in: playground, id: id) } }
                // "cardclick": opens the server card's popover (app-wide motion page).
                if options.contains("cardclick") { Task { await clickServerCard(in: playground, id: id) } }
                return
            }
            // The toolbar candidates are in their own windows.
            try? await Task.sleep(for: .milliseconds(800))
            if let sample = NSApp.windows.first(where: {
                $0.isVisible && $0.identifier?.rawValue.hasPrefix(sampleID) == true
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
                    let files = PlaygroundFilesState.shared
                    // The Own bars open their editor in the window, not a sheet.
                    let ownEditor = part == .finderToolbar ? files.finderHost == .own : files.toolbar == .own
                    if ownEditor {
                        files.ownCustomizeRequest += 1
                    } else {
                        sample.toolbar?.runCustomizationPalette(nil)
                    }
                    try? await Task.sleep(for: .milliseconds(800))
                    if !ownEditor || part == .filesWindow {
                        check("customize sheet", sample.attachedSheet != nil)
                    }
                }
                if GlassDebug.sink != nil, part == .finderToolbar || part == .filesWindow,
                    let action = [
                        "clickmenu", "rightclick", "dragedit", "menuedit", "presshold", "editpress", "sheetdrag",
                        "edgedrop", "editmotion",
                    ]
                    .first(where: options.contains)
                {
                    Task { await captureFinderToolbar(action, in: sample, id: id) }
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
                if let variant = PressVariant(rawValue: word) { preset.press = variant }
                if let variant = MeltVariant(rawValue: word) { preset.melt = variant }
                if let variant = CrumbLookVariant(rawValue: word) { preset.crumbLook = variant }
                if preset.part == .assistant, let part = AssistantSample.Part(rawValue: word) {
                    AssistantSample.capturePart = part
                }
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
            // standard / own also pick the Finder-style toolbar window's host.
            if let host = FinderHostVariant(rawValue: word) { PlaygroundFilesState.shared.finderHost = host }
            if word.hasPrefix("hold"), word.count > 4 { preset.hold = String(word.dropFirst(4)) }
        }
    }
#endif
