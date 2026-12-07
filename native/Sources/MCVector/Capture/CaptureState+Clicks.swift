// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit

    extension CaptureState {
        /// PLAYGROUND-segmented-click: clicks the end segments of both sliding
        /// switches with real mouse events (right end, then left end, three
        /// times), so a recording shows what a real pointer does to the thumb.
        /// Scripted presses do not go through AppKit's mouse handling.
        @MainActor
        static func clickSegmentEnds(in window: NSWindow, id: String) async {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                signal("[capture] accessibility required: \(id)")
                return
            }
            // Let capture.sh start recording first.
            try? await Task.sleep(for: .milliseconds(1500))
            for _ in 0..<3 {
                for key in ["source", "tab"] {
                    guard let frame = PlaygroundWindow.segmentedFrames[key] else { continue }
                    for end in [frame.maxX - 18, frame.minX + 18] {
                        await click(CGPoint(x: end, y: frame.midY), in: window, label: key)
                        try? await Task.sleep(for: .milliseconds(700))
                    }
                }
            }
            GlassDebug.log("capture", "clicks done")
        }

        /// One left click at a point in the window's SwiftUI global space
        /// (origin at the top left of the content view).
        @MainActor
        private static func click(_ point: CGPoint, in window: NSWindow, label: String) async {
            guard let content = window.contentView else { return }
            // CGEvent uses global coordinates with the origin at the top left
            // of the primary screen; AppKit frames start at its bottom left.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let contentTop = window.frame.minY + content.frame.maxY
            let screen = CGPoint(
                x: window.frame.minX + content.frame.minX + point.x, y: primaryHeight - contentTop + point.y)
            GlassDebug.log(
                "capture",
                String(
                    format: "click %@ at window (%.1f,%.1f) screen (%.1f,%.1f)", label, point.x, point.y,
                    screen.x, screen.y))
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: screen, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            GlassDebug.log("capture", "mouse down")
            try? await Task.sleep(for: .milliseconds(90))
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: screen, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            GlassDebug.log("capture", "mouse up")
        }

        /// Records real pointer events against the Own Finder-style toolbar.
        @MainActor
        static func captureFinderToolbar(_ action: String, in window: NSWindow, id: String) async {
            guard GlassDebug.sink != nil else { return }
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                signal("[capture] accessibility required: \(id)")
                return
            }
            // capture.sh starts CAPTURE_RECORD after the ready signal.
            await captureWait(1_500, step: "recording start", id: id)

            switch action {
            case "clickmenu":
                await clickToolbarSlot("group", in: window, button: .left, id: id)
                await captureWait(500, step: "group menu open", id: id)
                await pressEscape(id: id)
                await captureWait(500, step: "group menu dismissed", id: id)
                await clickToolbarSlot("new", in: window, button: .left, id: id)
                await captureWait(500, step: "new menu open", id: id)
                await pressEscape(id: id)
                await captureWait(500, step: "new menu dismissed", id: id)
            case "menuedit":
                // The user's path: right-click the toolbar, Customize Toolbar…, then drag.
                await chooseCustomizeFromToolbarMenu(in: window, id: id)
                if let trash = GlassDebug.slotScreenRect(for: "trash", in: window),
                    let rename = GlassDebug.slotScreenRect(for: "rename", in: window)
                {
                    await postDrag(
                        from: CGPoint(x: trash.midX, y: trash.midY), to: CGPoint(x: rename.midX, y: rename.midY),
                        label: "trash to rename", id: id)
                    await captureWait(800, step: "drop settled", id: id)
                }
            case "rightclick":
                await clickToolbarSlot("trash", in: window, button: .right, id: id)
                await captureWait(600, step: "trash context menu open", id: id)
                snapshot("rightclick-1", id: id)
                await pressEscape(id: id)
                await captureWait(600, step: "trash context menu dismissed", id: id)
                guard
                    let back = GlassDebug.slotScreenRect(for: "back", in: window),
                    let icons = GlassDebug.slotScreenRect(for: "icons", in: window)
                else {
                    GlassDebug.log("capture", "id=\(id) missing slot frame for back/icons gap")
                    return
                }
                let gap = CGPoint(x: (back.maxX + icons.minX) / 2, y: back.midY)
                GlassDebug.log(
                    "capture",
                    "id=\(id) point=toolbar-gap appkit=(\(gap.x),\(gap.y)) back=\(GlassDebug.rect(back)) icons=\(GlassDebug.rect(icons))"
                )
                await postMouseClick(at: gap, button: .right, label: "toolbar gap", id: id)
                await captureWait(600, step: "toolbar gap context menu open", id: id)
                snapshot("rightclick-2", id: id)
                await pressEscape(id: id)
                await captureWait(600, step: "toolbar gap context menu dismissed", id: id)
            case "dragedit":
                guard PlaygroundFilesState.shared.finderHost == .own else {
                    GlassDebug.log("capture", "id=\(id) drag edit skipped; host is not own")
                    return
                }
                PlaygroundFilesState.shared.ownCustomizeRequest += 1
                GlassDebug.log("capture", "id=\(id) ownCustomizeRequest incremented")
                await captureWait(800, step: "own editor open", id: id)
                guard
                    let trash = GlassDebug.slotScreenRect(for: "trash", in: window),
                    let rename = GlassDebug.slotScreenRect(for: "rename", in: window)
                else {
                    GlassDebug.log("capture", "id=\(id) missing slot frame for trash/rename drag")
                    return
                }
                let from = CGPoint(x: trash.midX, y: trash.midY)
                let to = CGPoint(x: rename.midX, y: rename.midY)
                GlassDebug.log(
                    "capture",
                    "id=\(id) window origin before drag=(\(window.frame.origin.x),\(window.frame.origin.y)) frame=\(GlassDebug.rect(window.frame))"
                )
                GlassDebug.log(
                    "capture",
                    "id=\(id) point=drag-trash-to-rename from=\(GlassDebug.rect(trash)) to=\(GlassDebug.rect(rename))")
                await postDrag(from: from, to: to, label: "trash to rename", id: id)
                await captureWait(800, step: "drop settled", id: id)
                GlassDebug.log(
                    "capture",
                    "id=\(id) window origin after drag=(\(window.frame.origin.x),\(window.frame.origin.y)) frame=\(GlassDebug.rect(window.frame))"
                )
            case "presshold":
                await pressHold(in: window, id: id)
            case "editpress":
                await editPress(in: window, id: id)
            case "sheetdrag":
                await sheetDrag(in: window, id: id)
            case "edgedrop":
                await edgeDrop(in: window, id: id)
            case "editmotion":
                await editMotion(in: window, id: id)
            default:
                GlassDebug.log("capture", "id=\(id) unknown Finder toolbar action=\(action)")
            }
            GlassDebug.log("capture", "id=\(id) action=\(action) done")
        }

        @MainActor
        private static func clickToolbarSlot(_ slotID: String, in window: NSWindow, button: CGMouseButton, id: String)
            async
        {
            guard let rect = GlassDebug.slotScreenRect(for: slotID, in: window) else {
                GlassDebug.log("capture", "id=\(id) missing slot frame for \(slotID)")
                return
            }
            let point = CGPoint(x: rect.midX, y: rect.midY)
            GlassDebug.log(
                "capture",
                "id=\(id) point=slot-\(slotID) button=\(button == .right ? "right" : "left") screen=\(GlassDebug.rect(rect))"
            )
            await postMouseClick(at: point, button: button, label: slotID, id: id)
        }

        @MainActor
        private static func postMouseClick(at point: CGPoint, button: CGMouseButton, label: String, id: String) async {
            let eventPoint = cgPoint(fromAppKitScreenPoint: point)
            let type: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
            let upType: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
            GlassDebug.log(
                "capture",
                "id=\(id) event=\(label) down appkit=(\(point.x),\(point.y)) cg=(\(eventPoint.x),\(eventPoint.y))")
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: eventPoint, mouseButton: button)?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(90))
            GlassDebug.log("capture", "id=\(id) event=\(label) up")
            CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: eventPoint, mouseButton: button)?
                .post(tap: .cghidEventTap)
        }

        /// Holds Open in Finder and Rename, to compare the press with the other bar.
        @MainActor
        private static func pressHold(in window: NSWindow, id: String) async {
            for slot in ["finder", "rename"] {
                guard let rect = GlassDebug.slotScreenRect(for: slot, in: window) else {
                    GlassDebug.log("capture", "id=\(id) missing slot frame for \(slot)")
                    continue
                }
                GlassDebug.log("capture", "id=\(id) hold \(slot) rect=\(GlassDebug.rect(rect))")
                await postHold(at: CGPoint(x: rect.midX, y: rect.midY), label: slot, id: id) {
                    snapshot("presshold-\(slot)", id: id)
                }
                await captureWait(900, step: "\(slot) released", id: id)
            }
        }

        /// While customizing: presses a menu button and a plain one with a
        /// small move (a press there used to stay held), then drags one.
        @MainActor
        private static func editPress(in window: NSWindow, id: String) async {
            PlaygroundFilesState.shared.ownCustomizeRequest += 1
            await captureWait(900, step: "own editor open", id: id)
            for slot in ["group", "trash"] {
                guard let rect = GlassDebug.slotScreenRect(for: slot, in: window) else {
                    GlassDebug.log("capture", "id=\(id) missing slot frame for \(slot)")
                    continue
                }
                await postHold(at: CGPoint(x: rect.midX, y: rect.midY), label: slot, id: id, move: 6) {}
                await captureWait(900, step: "\(slot) released", id: id)
            }
            if let trash = GlassDebug.slotScreenRect(for: "trash", in: window),
                let rename = GlassDebug.slotScreenRect(for: "rename", in: window)
            {
                await postDrag(
                    from: CGPoint(x: trash.midX, y: trash.midY), to: CGPoint(x: rename.midX, y: rename.midY),
                    label: "trash to rename", id: id)
                await captureWait(1_200, step: "drop settled", id: id)
            }
        }

        /// With Customize Toolbar… open: drags Get Info from the
        /// palette between Rename and Duplicate (pausing there, so the gap
        /// shows), then drags Trash back onto the palette to take it off.
        @MainActor
        private static func sheetDrag(in window: NSWindow, id: String) async {
            PlaygroundFilesState.shared.ownCustomizeRequest += 1
            await captureWait(1_200, step: "editor sheet open", id: id)
            // The editor is in the window itself, or in a popover's own window.
            let sheet =
                NSApp.windows.first { $0.isVisible && GlassDebug.slotScreenRect(for: "palette.info", in: $0) != nil }
                ?? window
            for shown in NSApp.windows where shown.isVisible {
                GlassDebug.log(
                    "capture",
                    "id=\(id) window=\(shown.windowNumber) ident=\(shown.identifier?.rawValue ?? "-") "
                        + "sheet=\(shown.isSheet) attached=\(shown.attachedSheet?.windowNumber ?? 0) "
                        + "sheets=\(shown.sheets.map(\.windowNumber)) "
                        + "children=\(shown.childWindows?.map { "\($0.windowNumber):\(type(of: $0))" } ?? []) "
                        + "frame=\(GlassDebug.rect(shown.frame))")
            }
            guard
                let info = GlassDebug.slotScreenRect(for: "palette.info", in: sheet),
                let rename = GlassDebug.slotScreenRect(for: "rename", in: window)
            else {
                GlassDebug.log("capture", "id=\(id) missing palette.info or rename frame")
                return
            }
            await postDrag(
                from: CGPoint(x: info.midX, y: info.midY - 10), to: CGPoint(x: rename.maxX - 3, y: rename.midY),
                label: "info to rename|duplicate", id: id, pause: 900)
            await captureWait(1_200, step: "info dropped", id: id)
            guard
                let trash = GlassDebug.slotScreenRect(for: "trash", in: window),
                let palette = GlassDebug.slotScreenRect(for: "palette.space", in: sheet)
            else {
                GlassDebug.log("capture", "id=\(id) missing trash or palette frame")
                return
            }
            await postDrag(
                from: CGPoint(x: trash.midX, y: trash.midY), to: CGPoint(x: palette.midX + 120, y: palette.midY),
                label: "trash to palette", id: id, pause: 600)
            await captureWait(1_200, step: "trash removed", id: id)
            // A click on the list closes the editor; then it opens again, to
            // record both ways.
            let list = CGPoint(x: window.frame.midX, y: window.frame.minY + 260)
            await postMouseClick(at: list, button: .left, label: "list outside editor", id: id)
            await captureWait(900, step: "editor closed by outside click", id: id)
            PlaygroundFilesState.shared.ownCustomizeRequest += 1
            await captureWait(1_200, step: "editor reopened", id: id)
        }

        /// The customizing motion: the bar lifts as the editor opens; Trash
        /// goes back to the palette (it melts away); Get Info hovers onto the
        /// middle of Rename (its group reaches toward the pointer) and drops
        /// there; then the default set is dropped on the bar (a wave).
        /// Trash goes first: after a drop onto the middle of a button, the
        /// next drag from the bar did not start (3 of 3 runs, 2026-12-07).
        @MainActor
        private static func editMotion(in window: NSWindow, id: String) async {
            PlaygroundFilesState.shared.ownCustomizeRequest += 1
            await captureWait(1_200, step: "editor open, bar lifted", id: id)
            let sheet =
                NSApp.windows.first { $0.isVisible && GlassDebug.slotScreenRect(for: "palette.info", in: $0) != nil }
                ?? window
            guard
                let trash = GlassDebug.slotScreenRect(for: "trash", in: window),
                let palette = GlassDebug.slotScreenRect(for: "palette.space", in: sheet)
            else {
                GlassDebug.log("capture", "id=\(id) missing trash or palette frame")
                return
            }
            await postDrag(
                from: CGPoint(x: trash.midX, y: trash.midY), to: CGPoint(x: palette.midX + 120, y: palette.midY),
                label: "trash to palette (dissolve)", id: id, pause: 400)
            await captureWait(1_200, step: "trash dissolved", id: id)
            guard
                let info = GlassDebug.slotScreenRect(for: "palette.info", in: sheet),
                let rename = GlassDebug.slotScreenRect(for: "rename", in: window)
            else {
                GlassDebug.log("capture", "id=\(id) missing palette.info or rename frame")
                return
            }
            await postDrag(
                from: CGPoint(x: info.midX, y: info.midY - 10), to: CGPoint(x: rename.midX + 4, y: rename.midY + 4),
                label: "info onto rename (magnet)", id: id, pause: 1_200)
            await captureWait(1_200, step: "info dropped onto rename", id: id)
            guard
                let defaults = GlassDebug.slotScreenRect(for: "palette.defaults", in: sheet),
                let back = GlassDebug.slotScreenRect(for: "back", in: window)
            else {
                GlassDebug.log("capture", "id=\(id) missing palette.defaults or back frame")
                return
            }
            await postDrag(
                from: CGPoint(x: defaults.minX + 40, y: defaults.midY), to: CGPoint(x: back.midX, y: back.midY),
                label: "default set onto bar (wave)", id: id, pause: 400)
            await captureWait(1_500, step: "default set landed", id: id)
        }

        /// With the editor open: drops palette buttons just inside the outer
        /// edge of a group (Rename's left edge, Trash's right edge), where a
        /// drop should join the group, then onto the middle of the gap left
        /// of Rename, where it should stand alone.
        @MainActor
        private static func edgeDrop(in window: NSWindow, id: String) async {
            PlaygroundFilesState.shared.ownCustomizeRequest += 1
            await captureWait(1_200, step: "editor open", id: id)
            let palette =
                NSApp.windows.first { $0.isVisible && GlassDebug.slotScreenRect(for: "palette.info", in: $0) != nil }
                ?? window
            let drops: [(item: String, label: String, target: (NSWindow) -> CGPoint?)] = [
                (
                    "info", "info to rename left edge",
                    { bar in
                        GlassDebug.slotScreenRect(for: "rename", in: bar).map { CGPoint(x: $0.minX + 3, y: $0.midY) }
                    }
                ),
                (
                    "quicklook", "quicklook to trash right edge",
                    { bar in
                        GlassDebug.slotScreenRect(for: "trash", in: bar).map { CGPoint(x: $0.maxX - 3, y: $0.midY) }
                    }
                ),
                (
                    "favorites", "favorites to gap middle",
                    { bar in
                        // The space between New and the group after it.
                        guard let new = GlassDebug.slotScreenRect(for: "new", in: bar),
                            let space = GlassDebug.slotScreenRect(for: "space-3", in: bar)
                        else { return nil }
                        GlassDebug.log("capture", "gap space-3=\(GlassDebug.rect(space)) new=\(GlassDebug.rect(new))")
                        return CGPoint(x: space.midX, y: new.midY)
                    }
                ),
            ]
            for drop in drops {
                guard let from = GlassDebug.slotScreenRect(for: "palette.\(drop.item)", in: palette),
                    let to = drop.target(window)
                else {
                    GlassDebug.log("capture", "id=\(id) missing frame for \(drop.label)")
                    continue
                }
                await postDrag(
                    from: CGPoint(x: from.midX, y: from.midY - 10), to: to, via: CGPoint(x: to.x, y: to.y - 40),
                    label: drop.label, id: id, pause: 700)
                await captureWait(1_200, step: "\(drop.label) dropped", id: id)
            }
        }

        /// Presses at `point`, optionally moves `move` points right in small
        /// steps, runs `whileHeld` after 400 ms, then releases.
        @MainActor
        private static func postHold(
            at point: CGPoint, label: String, id: String, move: CGFloat = 0, whileHeld: () -> Void
        ) async {
            let start = cgPoint(fromAppKitScreenPoint: point)
            GlassDebug.log("capture", "id=\(id) event=hold \(label) down cg=(\(start.x),\(start.y))")
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            var end = start
            if move > 0 {
                for step in 1...3 {
                    end = CGPoint(x: start.x + move * CGFloat(step) / 3, y: start.y)
                    CGEvent(
                        mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: end,
                        mouseButton: .left)?
                        .post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
            try? await Task.sleep(for: .milliseconds(400))
            whileHeld()
            GlassDebug.log("capture", "id=\(id) event=hold \(label) up cg=(\(end.x),\(end.y))")
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }

        @MainActor
        private static func postDrag(
            from start: CGPoint, to end: CGPoint, via: CGPoint? = nil, label: String, id: String, pause: Int = 0
        ) async {
            let startPoint = cgPoint(fromAppKitScreenPoint: start)
            let endPoint = cgPoint(fromAppKitScreenPoint: end)
            GlassDebug.log("capture", "id=\(id) event=drag \(label) down cg=(\(startPoint.x),\(startPoint.y))")
            CGEvent(
                mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: startPoint, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            // Through `via` first, when given, so the pointer comes to the end
            // from there (straight up into a gap, as a hand aiming at it does).
            let legs = [via.map(cgPoint(fromAppKitScreenPoint:)), endPoint].compactMap { $0 }
            var from = startPoint
            for (leg, to) in legs.enumerated() {
                for step in 1...12 {
                    let progress = CGFloat(step) / 12
                    let point = CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
                    GlassDebug.log(
                        "capture", "id=\(id) event=drag leg=\(leg) step=\(step)/12 cg=(\(point.x),\(point.y))")
                    CGEvent(
                        mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: point,
                        mouseButton: .left)?
                        .post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(33))
                }
                from = to
            }
            if pause > 0 {
                // Held over the target: small moves keep the drag session updating.
                for wiggle in 0..<(pause / 100) {
                    let point = CGPoint(x: endPoint.x + (wiggle.isMultiple(of: 2) ? 0.5 : -0.5), y: endPoint.y)
                    CGEvent(
                        mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: point,
                        mouseButton: .left)?
                        .post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            GlassDebug.log("capture", "id=\(id) event=drag mouseup cg=(\(endPoint.x),\(endPoint.y))")
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: endPoint, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }

        /// Right-clicks the toolbar's empty middle and chooses the menu's last
        /// item (Customize Toolbar…) with the keyboard: ↑ then Return.
        @MainActor
        static func chooseCustomizeFromToolbarMenu(in window: NSWindow, id: String) async {
            guard
                let back = GlassDebug.slotScreenRect(for: "back", in: window),
                let icons = GlassDebug.slotScreenRect(for: "icons", in: window)
            else {
                GlassDebug.log("capture", "id=\(id) missing slot frame for back/icons gap")
                return
            }
            let gap = CGPoint(x: (back.maxX + icons.minX) / 2, y: back.midY)
            await postMouseClick(at: gap, button: .right, label: "toolbar gap", id: id)
            await captureWait(600, step: "toolbar menu open", id: id)
            // The menu opens just below and right of the pointer; its only item is there.
            await postMouseClick(at: CGPoint(x: gap.x + 40, y: gap.y - 14), button: .left, label: "menu item", id: id)
            await captureWait(800, step: "editor open", id: id)
        }

        /// Saves the whole screen next to the glass trace (menus are their own
        /// windows, so a window capture would miss them).
        @MainActor
        private static func snapshot(_ name: String, id: String) {
            guard let trace = ProcessInfo.processInfo.environment["MCVECTOR_GLASS_LOG"], !trace.isEmpty else { return }
            let path = URL(fileURLWithPath: trace).deletingLastPathComponent().appendingPathComponent("\(name).png")
                .path
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", path]
            try? process.run()
            process.waitUntilExit()
            GlassDebug.log("capture", "id=\(id) snapshot=\(path)")
        }

        @MainActor
        private static func pressEscape(id: String) async {
            GlassDebug.log("capture", "id=\(id) event=Escape keycode=53 down")
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(40))
            GlassDebug.log("capture", "id=\(id) event=Escape keycode=53 up")
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
        }

        @MainActor
        private static func captureWait(_ milliseconds: Int, step: String, id: String) async {
            GlassDebug.log("capture", "id=\(id) wait=\(milliseconds)ms step=\(step)")
            try? await Task.sleep(for: .milliseconds(milliseconds))
        }

        @MainActor
        private static func cgPoint(fromAppKitScreenPoint point: CGPoint) -> CGPoint {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            return CGPoint(x: point.x, y: primaryHeight - point.y)
        }
    }
#endif
