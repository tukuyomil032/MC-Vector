// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Testing

    @testable import MCVector

    /// The parts native/scripts/parts.sh can write: ids the script can pass on, and the method
    /// each one is drawn with.
    @Suite("PartsCatalog")
    @MainActor
    struct PartsCatalogTests {
        @Test func idsAreUniqueAndSafeForFileNames() throws {
            guard #available(macOS 26, *) else { return }
            let ids = PartsCatalog.all.map(\.id)
            #expect(Set(ids).count == ids.count)
            for id in ids {
                #expect(id.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" }, "\(id)")
            }
        }

        @Test func everyPartHasAGroupATitleAndAWidth() throws {
            guard #available(macOS 26, *) else { return }
            for part in PartsCatalog.all {
                #expect(!part.group.isEmpty, "\(part.id)")
                #expect(!part.title.isEmpty, "\(part.id)")
                // The list line is tab separated.
                #expect(!part.title.contains("\t"), "\(part.id)")
                #expect(part.width > 0, "\(part.id)")
            }
        }

        /// ImageRenderer leaves out Liquid Glass and scroll views, so only the plain mark uses it.
        @Test func partsWithGlassOrScrollingAreCapturedInAWindow() throws {
            guard #available(macOS 26, *) else { return }
            let rendered = PartsCatalog.all.filter { $0.method == .renderer }.map(\.id)
            #expect(rendered == ["ai-mark"])
            #expect(PartsCatalog.part("ai-effort-ultra")?.method == .popover)
            #expect(PartsCatalog.part("plugins-toolbar")?.method == .toolbarWindow)
        }

        /// The dragged switches are pressed in a real toolbar; only those parts drag.
        @Test func onlyToolbarPartsDrag() throws {
            guard #available(macOS 26, *) else { return }
            let dragged = PartsCatalog.all.filter { $0.drag != nil }
            #expect(dragged.map(\.id) == ["plugins-toolbar-drag-tab", "plugins-toolbar-drag-source"])
            // One drag per switch, so the two pictures can be joined between the switches.
            #expect(dragged.compactMap(\.drag?.control) == [0, 1])
            for part in dragged {
                #expect(part.method == .toolbarWindow, "\(part.id)")
                #expect((0...1).contains(part.drag?.fraction ?? -1), "\(part.id)")
            }
        }

        /// Beta 3: the history list in both places, Apple Intelligence, and the macOS 15 look.
        @Test func beta3PartsAreListed() throws {
            guard #available(macOS 26, *) else { return }
            #expect(PartsCatalog.part("ai-history-sidebar")?.method == .window)
            #expect(PartsCatalog.part("ai-history-sidebar")?.width == 250)
            #expect(PartsCatalog.part("ai-history-popover")?.method == .popover)
            #expect(PartsCatalog.part("ai-model-apple")?.method == .popover)
            #expect(PartsCatalog.part("ai-chat-macos15")?.backdrop == true)
            #expect(PartsCatalog.part("ai-chat-approval-start") != nil)
        }

        /// Beta 5: Files on FilesKit, and the plugin search and button fixes.
        @Test func beta5PartsAreListed() throws {
            guard #available(macOS 26, *) else { return }
            #expect(PartsCatalog.part("files-info")?.method == .popover)
            for id in [
                "files-columns", "files-grouped", "files-world", "files-rename", "plugins-search", "plugins-card",
            ] {
                #expect(PartsCatalog.part(id)?.method == .window, "\(id)")
            }
            // Files parts open with a preset that sets the whole view, so each needs a fixed size.
            let sized = PartsCatalog.all.filter { $0.group == "Files" && $0.id != "files-rename" }
            #expect(sized.allSatisfy { $0.height != nil })
        }

        /// Beta 6: one drawing per scene of the proxy guide, the setup guide and what changed with them.
        @Test func beta6PartsAreListed() throws {
            guard #available(macOS 26, *) else { return }
            let scenes = PartsCatalog.all.filter { $0.id.hasPrefix("proxy-scene-") }
            #expect(scenes.map(\.id) == (1...ProxyGuideScene.allCases.count).map { "proxy-scene-\($0)" })
            for id in [
                "guide-start", "guide-files", "settings-about", "backup-create", "plugins-card-tilt",
                "plugins-install",
            ] {
                #expect(PartsCatalog.part(id)?.method == .window, "\(id)")
            }
        }

        /// 1.0.1: what its fixes look like; the two questions before quitting are real alerts.
        @Test func fixPartsAreListed() throws {
            guard #available(macOS 26, *) else { return }
            for id in ["settings-restart", "import-server", "server-memory", "ngrok-keychain"] {
                #expect(PartsCatalog.part(id)?.method == .window, "\(id)")
            }
            let alerts = PartsCatalog.all.filter { $0.method == .alert }
            #expect(alerts.map(\.id) == ["quit-running", "quit-settings"])
            #expect(alerts.allSatisfy { $0.alert != nil })
        }

        @Test func everyAreaIsCovered() throws {
            guard #available(macOS 26, *) else { return }
            let groups = Set(PartsCatalog.all.map(\.group))
            #expect(
                groups
                    == ["AI assistant", "Settings", "Plugins", "Files", "Guides", "Backups", "Servers", "Quitting"])
            #expect(PartsCatalog.part("settings-updates") != nil)
            #expect(PartsCatalog.part("missing") == nil)
        }
    }
#endif
