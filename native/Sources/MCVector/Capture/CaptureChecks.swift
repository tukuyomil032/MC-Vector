// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import AppKit
    import SwiftUI

    extension CaptureState {
        static var highCpuNoticeCount = 0
        static func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            signal(passed ? "[e2e] ok \(name)" : "[e2e] fail \(name): \(detail)")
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

            app.navigate(to: .dashboard)
            try? await Task.sleep(for: .milliseconds(400))
            guard let dashboardToolbar = main.toolbar else {
                check("toolbar on dashboard", false, "main window toolbar disappeared")
                return
            }
            let baselineIdentifiers = dashboardToolbar.items.map(\.itemIdentifier.rawValue)
            let expectedToolbarIdentifier = dashboardToolbar.identifier

            func checkToolbar(on route: AppRoute) {
                guard let toolbar = main.toolbar else {
                    check("toolbar on \(route.rawValue)", false, "main window toolbar disappeared")
                    return
                }
                let identifiers = toolbar.items.map(\.itemIdentifier.rawValue)
                if route == .files {
                    // SwiftUI may decorate the ids, so match by the item id inside.
                    let serverItems = ["server.start", "server.restart", "server.stop", "server.settings"]
                    let visibleServerItems = identifiers.filter { id in serverItems.contains { id.contains($0) } }
                    check("files toolbar hides server items", visibleServerItems.isEmpty, "found=\(visibleServerItems)")
                } else {
                    check(
                        "toolbar identifier on \(route.rawValue)",
                        toolbar.identifier == expectedToolbarIdentifier,
                        "actual=\(toolbar.identifier)"
                    )
                    check(
                        "toolbar items on \(route.rawValue)",
                        identifiers == baselineIdentifiers,
                        "expected=\(baselineIdentifiers) actual=\(identifiers)"
                    )
                }
            }

            var paletteChecked = Set<AppRoute>()
            func checkCustomizationPalette(on route: AppRoute) async {
                guard route != .files else { return }
                guard let toolbar = main.toolbar else {
                    check("customize toolbar on \(route.rawValue)", false, "main window toolbar disappeared")
                    return
                }
                toolbar.runCustomizationPalette(nil)
                try? await Task.sleep(for: .milliseconds(800))
                let sheet = main.attachedSheet
                check("customize sheet on \(route.rawValue)", sheet != nil)
                if let sheet { main.endSheet(sheet) }
                try? await Task.sleep(for: .milliseconds(300))
            }

            checkToolbar(on: .dashboard)
            paletteChecked.insert(.dashboard)
            await checkCustomizationPalette(on: .dashboard)

            for route in [AppRoute.files, .users, .files, .console, .dashboard] {
                app.navigate(to: route)
                try? await Task.sleep(for: .milliseconds(400))
                checkToolbar(on: route)
                if route != .files, paletteChecked.insert(route).inserted {
                    await checkCustomizationPalette(on: route)
                }
            }

            for route in AppRoute.serverViews where route != .files && !paletteChecked.contains(route) {
                app.navigate(to: route)
                try? await Task.sleep(for: .milliseconds(400))
                checkToolbar(on: route)
                paletteChecked.insert(route)
                await checkCustomizationPalette(on: route)
            }
            check("customization completed", NSApp.isRunning)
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
