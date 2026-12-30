// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import MCVectorCore
    import SwiftUI

    extension CaptureState {
        /// VERIFY-guide: the setup guide from no server to a running one, clicked like a person would,
        /// with software whose JAR is placed by hand and the stand-in for Java (no network).
        /// VERIFY-real-guide: the same with a real Paper and the Mac's own Java.
        static func verifyGuide(app: AppState, runtime: ServerRuntime, isReal: Bool) async {
            guard let guide = onboarding?.guide,
                let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain })
            else { return check("guide", false, "no main window") }
            buildAccessibilityTree()
            // The fixture's own servers, in its temporary data folder.
            for server in app.servers { _ = try? await CoreClient.deleteServer(id: server.id) }
            await app.reloadServers()
            check("no servers", app.servers.isEmpty, "\(app.servers.count)")

            if let onboarding, OnboardingRules.supportsTour { await verifyHandover(from: onboarding, in: main) }
            guide.start(app: app, runtime: runtime)
            await arrives(at: .add, guide)
            check("the main window is dark", guide.overlay?.parent === main, "no overlay on it")
            await clickCard("onboarding.guide.end", guide, opens: { !guide.isRunning && guide.overlay == nil })

            guide.start(app: app, runtime: runtime)
            await arrives(at: .add, guide)
            await click(L10n.t("nav.addServer"), in: main, opens: { guide.guide.step == .method })
            await cancelSheet(of: main)
            await arrives(at: .add, guide)
            await click(L10n.t("nav.addServer"), in: main, opens: { guide.guide.step == .method })
            guard let created = await createServer(app: app, in: main, guide, isReal: isReal) else { return }

            let frame = main.frame
            resizeMainWindow(to: CGSize(width: 720, height: 520))
            await verifyClickRouting("small", in: main, guide)
            main.setFrame(frame, display: true)
            await verifyClickRouting("full", in: main, guide)
            guard let start = main.toolbarItemFrame("server.start") else {
                return check("start button", false, "not in the toolbar")
            }
            await press(at: start, in: main)
            await arrives(at: .eula, guide)
            await acceptEula(in: main)
            if await waitForCaptureCondition({ guide.guide.step == .java }) {
                return check("Java", false, "this Mac has none that is new enough")
            }
            await arrives(at: .done, guide, attempts: isReal ? 1200 : 100)
            await clickCard("onboarding.guide.done.action", guide, opens: { guide.guide.step == .join })
            await clickCard("onboarding.guide.finish", guide, opens: { !guide.isRunning && guide.overlay == nil })
            check("runs", runtime.status(of: created) == "online", runtime.status(of: created))
            await runtime.stop(created)

            // A toolbar without the button: the card has one. The person's own toolbar is not saved over.
            guard let toolbar = main.toolbar,
                let place = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == "server.start" })
            else { return check("toolbar", false, "no start button") }
            let saves = toolbar.autosavesConfiguration
            toolbar.autosavesConfiguration = false
            let item = toolbar.items[place].itemIdentifier
            toolbar.removeItem(at: place)
            guide.start(app: app, runtime: runtime)
            await arrives(at: .start, guide)
            await clickCard(
                "server.actions.start", guide, opens: { runtime.status(of: created) == "online" })
            toolbar.insertItem(withItemIdentifier: item, at: place)
            toolbar.autosavesConfiguration = saves
            await arrives(at: .done, guide, attempts: isReal ? 1200 : 100)
            pressEscape(in: main)
            check("Escape ends it", !guide.isRunning, "still running")
            await runtime.stop(created)
            if !isReal { await verifyJavaQuestion(app: app, runtime: runtime, in: main, guide, serverID: created) }
        }

        /// Asks macOS which window a click would go to: the main one in the hole, the dark one elsewhere.
        /// The other clicks here are sent to a window directly, so they would not notice.
        private static func verifyClickRouting(
            _ size: String, in main: NSWindow, _ guide: SetupGuideRunner
        ) async {
            try? await Task.sleep(for: .milliseconds(600))
            guard let button = main.toolbarItemFrame("server.start"), let overlay = guide.overlay else {
                return check("click routing, \(size)", false, "no button or overlay")
            }
            // Above other apps' windows while it asks: macOS answers with the frontmost of all.
            for window in [main, overlay] { window.level = .floating }
            try? await Task.sleep(for: .milliseconds(200))
            let hits = [
                CGPoint(x: button.midX, y: button.midY),
                CGPoint(x: main.frame.midX, y: main.frame.midY),
                CGPoint(x: main.frame.midX, y: main.frame.maxY - 20),
            ].map { NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) }
            for window in [main, overlay] { window.level = .normal }
            let expected = [main.windowNumber, overlay.windowNumber, overlay.windowNumber]
            check("click routing, \(size)", hits == expected, "hole, dark, title bar: \(hits), not \(expected)")
        }

        /// The question for a missing Java, as if the Mac's own were too old: a yes starts the server,
        /// a no ends the guide.
        private static func verifyJavaQuestion(
            app: AppState, runtime: ServerRuntime, in main: NSWindow, _ guide: SetupGuideRunner, serverID: String
        ) async {
            for answer in ["native.java.startWithSystem", "common.cancel"] {
                guide.start(app: app, runtime: runtime)
                await arrives(at: .start, guide)
                runtime.pendingJava = .init(serverID: serverID, action: .start, required: 99, systemMajor: 17)
                await arrives(at: .java, guide)
                guard let alert = main.attachedSheet else { return check("Java question", false, "none") }
                if answer == "common.cancel" {
                    await click(L10n.t(answer), in: alert, opens: { !guide.isRunning })
                } else {
                    await click(L10n.t(answer), in: alert, opens: { runtime.status(of: serverID) == "online" })
                    await arrives(at: .done, guide)
                    guide.end()
                    await runtime.stop(serverID)
                }
            }
        }

        /// The tour's last page leads to the guide in the main window; closing the tour does not.
        private static func verifyHandover(from onboarding: OnboardingCoordinator, in main: NSWindow) async {
            onboarding.scriptedReduceMotion = false
            openTour(onboarding, .ready)
            guard let closed = onboarding.tourWindow else { return check("tour", false, "none") }
            await click(L10n.t("common.close"), in: closed, opens: { !onboarding.showsTour })
            try? await Task.sleep(for: .milliseconds(500))
            check("no guide after closing the tour", !onboarding.guide.isRunning, "it runs")
            openTour(onboarding, .ready)
            guard let tour = onboarding.tourWindow else { return check("tour again", false, "none") }
            await click(L10n.t("onboarding.tour.start"), in: tour, opens: { onboarding.isLanding })
            let follows = await waitForCaptureCondition(attempts: 100) { onboarding.guide.isRunning }
            check("the guide follows", follows, "it does not")
            await arrives(at: .add, onboarding.guide)
            check("in the main window", onboarding.guide.overlay?.parent === main, "elsewhere")
            onboarding.guide.end()
        }

        /// From the choice of the way to the step that starts the server; its id.
        private static func createServer(
            app: AppState, in main: NSWindow, _ guide: SetupGuideRunner, isReal: Bool
        ) async -> String? {
            let model = CreateServerModel()
            model.name = "guided"
            model.portText = "25591"
            model.memoryText = "2"
            if !isReal { model.software = "Spigot" }
            pendingCreateServerModel = model
            guard await waitForCaptureCondition({ main.attachedSheet != nil }), let choice = main.attachedSheet else {
                check("choice sheet", false, "none")
                return nil
            }
            let title = L10n.t(AddServerChoiceSheet.Choice.create.titleKey)
            await press(in: choice, named: title) { buttons(L10n.t("common.next"), in: choice).isEmpty == false }
            await click(L10n.t("common.next"), in: choice, opens: { guide.guide.step == .form(isImport: false) })
            // The form may come in the same window.
            let create = L10n.t("common.create")
            guard
                await waitForCaptureCondition({
                    main.attachedSheet.map { !buttons(create, in: $0).isEmpty } ?? false
                }), let form = main.attachedSheet
            else {
                check("form sheet", false, "none")
                return nil
            }
            check("the form is lit", await waitForCaptureCondition { guide.overlay?.parent === form }, "it is not")
            await click(create, in: form, opens: { guide.guide.step != .form(isImport: false) })
            if !isReal {
                await arrives(at: .manualJar, guide)
                check("shows the server's files", app.route == .files, "\(app.route)")
                if let path = app.selectedServer?.path {
                    try? Data("jar".utf8).write(to: URL(fileURLWithPath: path).appendingPathComponent("server.jar"))
                }
                await clickCard("onboarding.guide.manualJar.action", guide, opens: { guide.guide.step == .start })
            }
            await arrives(at: .start, guide, attempts: isReal ? 1200 : 100)
            check("the toolbar is there", app.route == .dashboard, "\(app.route)")
            return guide.guide.serverID
        }

        private static func acceptEula(in main: NSWindow) async {
            guard await waitForCaptureCondition({ main.attachedSheet != nil }), let sheet = main.attachedSheet else {
                return check("EULA sheet", false, "none")
            }
            let accept = L10n.t("server.eula.acceptAndStart")
            guard await waitForCaptureCondition({ !elements(.checkBox, in: sheet).isEmpty }),
                let box = elements(.checkBox, in: sheet).first
            else { return check("EULA consent", false, describeElements(of: sheet)) }
            try? await Task.sleep(for: .milliseconds(600))
            await press(at: CGRect(x: box.maxX - 20, y: box.midY, width: 2, height: 2), in: sheet, isTracked: true)
            await click(accept, in: sheet, opens: { main.attachedSheet == nil })
        }

        private static func arrives(
            at step: SetupGuide.Step, _ guide: SetupGuideRunner, attempts: Int = 100
        ) async {
            let isThere = await waitForCaptureCondition(attempts: attempts) { guide.guide.step == step }
            check("step \(step.name ?? "-")", isThere, "at \(guide.guide.step)")
            // Its card comes with the window or sheet it belongs to.
            let title = L10n.t("onboarding.guide.\(step.name ?? "").title")
            let hasCard = await waitForCaptureCondition { guide.overlay.map { showsHeading(title, in: $0) } ?? false }
            check("card \(step.name ?? "-")", hasCard, guide.overlay.map(describeElements) ?? "no overlay")
            // Time to see it, for a recording.
            try? await Task.sleep(for: .milliseconds(700))
        }

        private static func clickCard(_ key: String, _ guide: SetupGuideRunner, opens: () -> Bool) async {
            guard let overlay = guide.overlay else { return check("card with \(key)", false, "no overlay") }
            await click(L10n.t(key), in: overlay, opens: opens)
        }

        /// A button whose name also has its hint, such as a choice.
        private static func press(in window: NSWindow, named title: String, until isDone: () -> Bool) async {
            guard await waitForCaptureCondition({ !buttons(startingWith: title, in: window).isEmpty }),
                let frame = buttons(startingWith: title, in: window).first
            else { return check("choose \(title)", false, describeElements(of: window)) }
            try? await Task.sleep(for: .milliseconds(600))
            await press(at: frame, in: window)
            check("choose \(title)", await waitForCaptureCondition(isDone), "nothing chosen")
        }

        private static func cancelSheet(of main: NSWindow) async {
            guard await waitForCaptureCondition({ main.attachedSheet != nil }), let sheet = main.attachedSheet else {
                return check("sheet to cancel", false, "none")
            }
            await click(L10n.t("common.cancel"), in: sheet, opens: { main.attachedSheet == nil })
        }

        private static func pressEscape(in window: NSWindow) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                    charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)
            else { return }
            NSApp.sendEvent(event)
        }
    }
#endif
