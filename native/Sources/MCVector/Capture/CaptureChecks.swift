// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import AppKit
    import SwiftUI

    @MainActor
    private struct ToolbarCaptureBaseline {
        let identifier: String
        let itemIdentifiers: [String]

        init(toolbar: NSToolbar) {
            identifier = toolbar.identifier
            var identifiers: [String] = []
            for item in toolbar.items {
                identifiers.append(item.itemIdentifier.rawValue)
            }
            itemIdentifiers = identifiers
        }
    }

    private let serverToolbarIdentifiers = ["server.start", "server.restart", "server.stop", "server.settings"]

    extension CaptureState {
        static var highCpuNoticeCount = 0
        static func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            signal(passed ? "[e2e] ok \(name)" : "[e2e] fail \(name): \(detail)")
        }

        /// Polls `condition` every 100 ms (3 s by default) instead of a fixed sleep that a slow
        /// CI runner can outlast (Quick Look's closing animation, for one).
        static func waitForCaptureCondition(
            attempts: Int = 30,
            _ condition: () -> Bool
        ) async -> Bool {
            for _ in 0..<attempts {
                if condition() { return true }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return condition()
        }

        /// "Customize Toolbar…" on server views except the Files browser.
        /// AppKit used to crash while the sheet measured the toolbar search field.
        static func verifyToolbarCustomization(app: AppState) async {
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                main.toolbar != nil
            else {
                check("toolbar", false, "no main window toolbar")
                return
            }

            guard await navigateToDashboard(app: app, main: main) else {
                check("toolbar route dashboard ready", false, "main window toolbar did not settle")
                return
            }
            guard let dashboardToolbar = main.toolbar else {
                check("toolbar on dashboard", false, "main window toolbar disappeared")
                return
            }
            let baseline = ToolbarCaptureBaseline(toolbar: dashboardToolbar)

            var paletteChecked = Set<AppRoute>()
            checkToolbar(on: .dashboard, main: main, baseline: baseline)
            paletteChecked.insert(.dashboard)
            guard await checkCustomizationPalette(on: .dashboard, main: main) else { return }

            for route in [AppRoute.files, .users, .files, .console, .dashboard] {
                let shouldCheckPalette = markPaletteIfNeeded(route, checked: &paletteChecked)
                guard
                    await verifyToolbarRoute(
                        route,
                        app: app,
                        main: main,
                        baseline: baseline,
                        checkPalette: shouldCheckPalette
                    )
                else { return }
            }

            for route in routesNeedingPaletteCheck(alreadyChecked: paletteChecked) {
                paletteChecked.insert(route)
                guard
                    await verifyToolbarRoute(
                        route, app: app, main: main, baseline: baseline, checkPalette: true)
                else { return }
            }
            check("customization completed", NSApp.isRunning)
        }

        private static func markPaletteIfNeeded(_ route: AppRoute, checked: inout Set<AppRoute>) -> Bool {
            guard route != .files else { return false }
            return checked.insert(route).inserted
        }

        private static func routesNeedingPaletteCheck(alreadyChecked: Set<AppRoute>) -> [AppRoute] {
            AppRoute.serverViews.filter { $0 != .files && !alreadyChecked.contains($0) }
        }

        private static func verifyToolbarRoute(
            _ route: AppRoute,
            app: AppState,
            main: NSWindow,
            baseline: ToolbarCaptureBaseline,
            checkPalette: Bool
        ) async -> Bool {
            guard await navigateAndWait(for: route, app: app, main: main, baseline: baseline) else { return false }
            checkToolbar(on: route, main: main, baseline: baseline)
            guard checkPalette else { return true }
            return await checkCustomizationPalette(on: route, main: main)
        }

        private static func navigateToDashboard(app: AppState, main: NSWindow) async -> Bool {
            signal("[capture] toolbar progress route dashboard navigation begin")
            app.navigate(to: .dashboard)
            signal("[capture] toolbar progress route dashboard navigation requested")
            let settled = await waitForCaptureCondition {
                app.route == .dashboard && main.toolbar != nil
            }
            signal("[capture] toolbar progress route dashboard settled=\(settled)")
            return settled
        }

        private static func navigateAndWait(
            for route: AppRoute,
            app: AppState,
            main: NSWindow,
            baseline: ToolbarCaptureBaseline
        ) async -> Bool {
            signal("[capture] toolbar progress route \(route.rawValue) navigation begin")
            app.navigate(to: route)
            signal("[capture] toolbar progress route \(route.rawValue) navigation requested")
            let settled = await waitForCaptureCondition {
                guard app.route == route, let toolbar = main.toolbar else { return false }
                return toolbarMatches(toolbar, on: route, baseline: baseline)
            }
            signal("[capture] toolbar progress route \(route.rawValue) settled=\(settled)")
            check("toolbar route \(route.rawValue) ready", settled, "toolbar state did not settle")
            return settled
        }

        private static func toolbarMatches(
            _ toolbar: NSToolbar,
            on route: AppRoute,
            baseline: ToolbarCaptureBaseline
        ) -> Bool {
            let identifiers = toolbar.items.map(\.itemIdentifier.rawValue)
            if route == .files {
                return !identifiers.contains { id in serverToolbarIdentifiers.contains { id.contains($0) } }
            }
            return toolbar.identifier == baseline.identifier && identifiers == baseline.itemIdentifiers
        }

        private static func checkToolbar(on route: AppRoute, main: NSWindow, baseline: ToolbarCaptureBaseline) {
            guard let toolbar = main.toolbar else {
                check("toolbar on \(route.rawValue)", false, "main window toolbar disappeared")
                return
            }
            let identifiers = toolbar.items.map(\.itemIdentifier.rawValue)
            if route == .files {
                // SwiftUI may decorate the ids, so match by the item id inside.
                let visibleServerItems = identifiers.filter { id in
                    serverToolbarIdentifiers.contains { id.contains($0) }
                }
                check("files toolbar hides server items", visibleServerItems.isEmpty, "found=\(visibleServerItems)")
                return
            }
            check(
                "toolbar identifier on \(route.rawValue)",
                toolbar.identifier == baseline.identifier,
                "actual=\(toolbar.identifier)"
            )
            check(
                "toolbar items on \(route.rawValue)",
                identifiers == baseline.itemIdentifiers,
                "expected=\(baseline.itemIdentifiers) actual=\(identifiers)"
            )
        }

        private static func checkCustomizationPalette(on route: AppRoute, main: NSWindow) async -> Bool {
            guard route != .files else { return true }
            guard let toolbar = main.toolbar else {
                check("customize toolbar on \(route.rawValue)", false, "main window toolbar disappeared")
                return false
            }
            signal("[capture] toolbar progress palette \(route.rawValue) run begin")
            toolbar.runCustomizationPalette(nil)
            signal("[capture] toolbar progress palette \(route.rawValue) run returned")
            let appeared = await waitForCaptureCondition { main.attachedSheet != nil }
            let sheet = main.attachedSheet
            check("customize sheet on \(route.rawValue)", appeared && sheet != nil)
            signal(
                "[capture] toolbar progress palette \(route.rawValue) sheet appeared=\(appeared && sheet != nil)")
            guard let sheet else { return false }
            signal("[capture] toolbar progress palette \(route.rawValue) endSheet begin")
            main.endSheet(sheet, returnCode: .cancel)
            signal("[capture] toolbar progress palette \(route.rawValue) endSheet returned")
            let dismissed = await waitForCaptureCondition { main.attachedSheet == nil }
            signal("[capture] toolbar progress palette \(route.rawValue) dismissal settled=\(dismissed)")
            check("customize sheet dismissed on \(route.rawValue)", dismissed, "sheet remained attached")
            return dismissed
        }

        static func verifyNavigation(app: AppState) async {
            let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            for route in AppRoute.allCases {
                app.navigate(to: route)
                try? await Task.sleep(for: .milliseconds(500))
                // These routes intentionally open the Settings window instead of
                // replacing the main content (AppState.navigate).
                if route == .properties || route == .generalSettings {
                    let settings = NSApp.windows.first { $0.isVisible && $0 !== main && $0.frame.width > 500 }
                    check("route \(route.rawValue)", settings != nil, "Settings window did not open")
                    settings?.performClose(nil)
                    try? await Task.sleep(for: .milliseconds(100))
                } else {
                    check("route \(route.rawValue)", app.route == route, "actual=\(app.route.rawValue)")
                }
            }
            app.openSettings(.app(.general))
            try? await Task.sleep(for: .milliseconds(500))
            let settings = NSApp.windows.first { $0.isVisible && $0 !== main && $0.frame.width > 500 }
            check("Settings opened", settings != nil)
            settings?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(500))
            check("Settings closed", settings != nil && settings?.isVisible == false)
            main?.makeKeyAndOrderFront(nil)
            check("navigation completed", NSApp.isRunning)
        }
    }
#endif
