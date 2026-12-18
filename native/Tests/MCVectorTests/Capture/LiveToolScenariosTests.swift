// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import MCVectorAssistant
    import Testing

    @testable import MCVector

    struct LiveToolScenariosTests {
        @Test func scenarioTargetsMatchCatalogAndAppleSubset() {
            let catalog = Set(MCVectorToolCatalog.groups.flatMap { $0.tools.map(\.id) })
            let all = LiveToolScenarios.selected(tools: nil, groups: nil, available: catalog).flatMap(\.steps)
            #expect(Set(all.map(\.tool)) == catalog)
            #expect(all.count == 35)
            let apple = LiveToolScenarios.selected(
                tools: nil, groups: nil, available: LiveToolScenarios.appleTools
            ).flatMap(\.steps)
            #expect(apple.count == 9)
            #expect(Set(apple.map(\.tool)) == LiveToolScenarios.appleTools)
        }

        @Test func filtersKeepOnlyTransitiveSetupInExecutionOrder() {
            let files = LiveToolScenarios.selected(tools: ["trash_files"], groups: ["files"], available: nil)
            #expect(
                files.flatMap(\.steps).map(\.id) == [
                    "create-live-directory", "create-note-file", "rename_file", "move_files", "trash_files",
                ])
            #expect(files.flatMap(\.steps).map(\.isSetup) == [true, true, true, true, false])

            let deletion = LiveToolScenarios.selected(
                tools: ["delete_server"], groups: ["server-delete"], available: nil)
            #expect(deletion.map(\.id) == ["server-management", "server-delete"])
            #expect(deletion.flatMap(\.steps).map(\.tool) == ["clone_server", "delete_server"])
            #expect(deletion.flatMap(\.steps).map(\.isSetup) == [true, false])
        }
    }
#endif
