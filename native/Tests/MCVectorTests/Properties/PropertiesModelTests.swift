// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// A small layout the tests read through PropertiesModel: two visible cards, a
/// card whose only key is hidden, and an empty card. The model takes it as its
/// layout; the app's shipped layout is covered by PropertiesLayoutTests.
private let testLayoutJSON = """
    {
      "hidden": ["secret-hidden"],
      "categories": [
        {
          "id": "general", "title": {"en": "General", "ja": "一般"}, "symbol": "gearshape", "column": 0,
          "keys": [
            {"key": "motd", "control": "text", "label": {"en": "MOTD", "ja": "MOTD"}},
            {"key": "max-players", "control": "number", "min": 1, "max": 100, "step": 1,
             "label": {"en": "Max", "ja": "最大"}},
            {"key": "gamemode", "control": "choice", "choices": ["survival", "creative"],
             "label": {"en": "Mode", "ja": "モード"}},
            {"key": "online-mode", "control": "toggle", "label": {"en": "Online", "ja": "オンライン"}}
          ]
        },
        {
          "id": "hidden-card", "title": {"en": "Hidden", "ja": "隠し"}, "symbol": "eye.slash", "column": 1,
          "keys": [{"key": "secret-hidden", "control": "secret", "label": {"en": "S", "ja": "S"}}]
        },
        {
          "id": "empty-card", "title": {"en": "Empty", "ja": "空"}, "symbol": "tray", "column": 1,
          "keys": []
        }
      ]
    }
    """

@Suite("PropertiesModel")
@MainActor
struct PropertiesModelTests {
    private func layout() throws -> PropertiesLayout {
        try JSONDecoder().decode(PropertiesLayout.self, from: Data(testLayoutJSON.utf8))
    }

    private func key(_ name: String) throws -> PropertiesLayout.Key {
        try #require(try layout().categories.flatMap(\.keys).first { $0.key == name })
    }

    private func propertiesURL(_ clone: ServerProfile) -> URL {
        ServerClone.folder(of: clone).appendingPathComponent("server.properties")
    }

    private func writeProperties(_ text: String, to clone: ServerProfile) throws {
        try TestDirectory.write(text, to: "server.properties", in: ServerClone.folder(of: clone))
    }

    private func readProperties(_ clone: ServerProfile) throws -> String {
        try String(contentsOf: propertiesURL(clone), encoding: .utf8)
    }

    /// A model on the copy, loaded the way the view loads it.
    private func loaded(_ clone: ServerProfile) async throws -> PropertiesModel {
        let model = PropertiesModel(serverID: clone.id, software: "Paper", version: "1.21.10", layout: try layout())
        await model.reload(software: "Paper", version: "1.21.10")
        return model
    }

    // MARK: Load

    @Test func reloadReadsTheFileAndShowsTheDefaultsForTheRest() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            #expect(model.load == .loaded)
            #expect(model.values["motd"] == "server-3")
            #expect(model.values["server-port"] == "25567")
            #expect(model.values["max-players"] == "")
            #expect(model.fileKeys == ["motd", "server-port"])
            #expect(model.baseline == model.values)
            #expect(!model.isDirty)
        }
    }

    @Test func aMissingFileShowsTheDefaultsAndDoesNotFail() async throws {
        try await ServerClone.with { clone in
            try FileManager.default.removeItem(at: propertiesURL(clone))
            let model = try await loaded(clone)
            #expect(model.load == .loaded)
            #expect(model.fileKeys.isEmpty)
            // Every key of every card gets its default, hidden ones included.
            #expect(
                model.values.keys.sorted() == ["gamemode", "max-players", "motd", "online-mode", "secret-hidden"])
            #expect(model.values.values.allSatisfy { $0.isEmpty })
        }
    }

    @Test func aMalformedFileFailsTheLoad() async throws {
        try await ServerClone.with { clone in
            try writeProperties("this line has no equals sign\n", to: clone)
            let model = try await loaded(clone)
            guard case .failed(let error) = model.load else {
                Issue.record("expected a failed load, got \(model.load)")
                return
            }
            #expect(error.code == "properties.malformed")
        }
    }

    @Test func aServerTheCoreDoesNotKnowFailsTheLoad() async throws {
        _ = try TestCore.dataDirectory()
        let model = PropertiesModel(serverID: UUID().uuidString.lowercased(), layout: try layout())
        await model.reload(software: nil, version: nil)
        guard case .failed(let error) = model.load else {
            Issue.record("expected a failed load, got \(model.load)")
            return
        }
        #expect(error.code == "server.not_found")
    }

    @Test func reloadAgainReadsTheFileAgain() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            try writeProperties("motd=changed-on-disk\nserver-port=25567\n", to: clone)
            await model.reloadAgain()
            #expect(model.values["motd"] == "changed-on-disk")
            #expect(!model.isDirty)
        }
    }

    // MARK: Layout

    @Test func aCardShowsItsVisibleKeysAndEmptyOrHiddenCardsDisappear() throws {
        let model = PropertiesModel(serverID: "layout", layout: try layout())
        let general = try #require(model.category("general"))
        #expect(model.visibleKeys(of: general).map(\.key) == ["motd", "max-players", "gamemode", "online-mode"])
        #expect(model.visibleCategories.map(\.id) == ["general"])
        #expect(model.category("missing") == nil)
    }

    @Test func withoutTheSchemaEveryKeyExists() throws {
        // The schema is bundled with the app; without it, nothing is known to be missing.
        let model = PropertiesModel(serverID: "exists", layout: try layout())
        #expect(model.exists("anything-at-all"))
        #expect(model.docs.isEmpty)
    }

    // MARK: Range notes

    @Test func aNumberOutsideItsRangeShowsItsLimit() throws {
        let model = PropertiesModel(serverID: "range", layout: try layout())
        let maxPlayers = try key("max-players")
        model.values["max-players"] = "500"
        #expect(model.rangeNote(for: maxPlayers) == L10n.t("native.properties.max", ["value": "100"]))
        model.values["max-players"] = "0"
        #expect(model.rangeNote(for: maxPlayers) == L10n.t("native.properties.min", ["value": "1"]))
        model.values["max-players"] = "50"
        #expect(model.rangeNote(for: maxPlayers) == nil)
        model.values["max-players"] = "lots"
        #expect(model.rangeNote(for: maxPlayers) == nil)
    }

    @Test func onlyNumbersHaveRangeNotes() throws {
        let model = PropertiesModel(serverID: "range-kinds", layout: try layout())
        model.values["motd"] = "500"
        #expect(model.rangeNote(for: try key("motd")) == nil)
    }

    // MARK: Editing

    @Test func aChangedValueIsDirtyAndTheChangedKeysAreSorted() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            model.values["online-mode"] = "true"
            model.values["motd"] = "Edited"
            #expect(model.isDirty)
            #expect(model.changedKeys == ["motd", "online-mode"])

            model.discard()
            #expect(model.values == model.baseline)
            #expect(!model.isDirty)
        }
    }

    // MARK: Save

    @Test func savingWritesOnlyTheChangedKeysAndSaysSo() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            let feedback = FeedbackCenter()
            model.values["motd"] = "Hello there"

            let result = await model.save(isRunning: false, feedback: feedback)
            #expect(result?.portChangedTo == nil)
            #expect(!model.isDirty)
            #expect(model.baseline == model.values)
            #expect(model.justSaved)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("properties.saveSuccess"))

            let text = try readProperties(clone)
            #expect(text.contains("motd=Hello there"))
            #expect(text.contains("server-port=25567"))
        }
    }

    @Test func savingWhileTheServerRunsSaysItNeedsARestart() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            let feedback = FeedbackCenter()
            model.values["motd"] = "Restart me"
            _ = await model.save(isRunning: true, feedback: feedback)
            #expect(feedback.toast?.kind == .info)
            #expect(feedback.toast?.title == L10n.t("native.properties.savedRestart"))
        }
    }

    @Test func aChangedPortIsReportedBySave() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            model.values["server-port"] = "25599"
            let result = await model.save(isRunning: false, feedback: FeedbackCenter())
            #expect(result?.portChangedTo == 25599)
            #expect(try readProperties(clone).contains("server-port=25599"))
        }
    }

    @Test func aNumberAboveItsMaximumIsClampedWhenSaved() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            model.values["max-players"] = "500"
            _ = await model.save(isRunning: false, feedback: FeedbackCenter())
            #expect(model.values["max-players"] == "100")
            #expect(try readProperties(clone).contains("max-players=100"))
        }
    }

    @Test func aNumberBelowItsMinimumIsClampedWhenSaved() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            model.values["max-players"] = "0"
            _ = await model.save(isRunning: false, feedback: FeedbackCenter())
            #expect(model.values["max-players"] == "1")
            #expect(try readProperties(clone).contains("max-players=1"))
        }
    }

    @Test func unknownLinesInTheFileStayWhenOtherValuesSave() async throws {
        try await ServerClone.with { clone in
            try writeProperties("motd=server-3\nserver-port=25567\ncustom-line=keep-me\n", to: clone)
            let model = try await loaded(clone)
            #expect(model.fileKeys.contains("custom-line"))
            model.values["motd"] = "Edited"
            _ = await model.save(isRunning: false, feedback: FeedbackCenter())
            let text = try readProperties(clone)
            #expect(text.contains("custom-line=keep-me"))
            #expect(text.contains("motd=Edited"))
        }
    }

    @Test func savingWithoutChangesWritesNothing() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            let before = try readProperties(clone)
            let feedback = FeedbackCenter()
            #expect(await model.save(isRunning: false, feedback: feedback) == nil)
            #expect(feedback.toast == nil)
            #expect(try readProperties(clone) == before)
        }
    }

    @Test func aValueTheCoreRefusesKeepsTheEditsAndShowsTheError() async throws {
        try await ServerClone.with { clone in
            let model = try await loaded(clone)
            let feedback = FeedbackCenter()
            model.values["motd"] = "line one\nline two"
            #expect(await model.save(isRunning: false, feedback: feedback) == nil)
            #expect(model.isDirty)
            #expect(!model.justSaved)
            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("properties.saveFailed"))
        }
    }

    /// Saving a server.properties that does not exist yet writes it, as React
    /// does. Used to fail with `properties.missing`: the FFI called the strict save.
    @Test func savingOverAMissingFileWritesIt() async throws {
        try await ServerClone.with { clone in
            try FileManager.default.removeItem(at: propertiesURL(clone))
            let model = try await loaded(clone)
            model.values["max-players"] = "5"
            let result = await model.save(isRunning: false, feedback: FeedbackCenter())
            #expect(result != nil)
            #expect(try readProperties(clone).contains("max-players=5"))
        }
    }
}
