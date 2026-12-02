// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("FilesValidationReport")
@MainActor
struct FilesValidationSheetTests {
    @Test func reportsKeepNamesLinesMessagesAndUniqueIdentity() {
        let first = FilesValidationReport(name: "a.yml", problems: [(2, "bad"), (7, "worse")])
        let second = FilesValidationReport(name: "a.yml", problems: [])
        #expect(first.id != second.id)
        #expect(first.name == "a.yml")
        #expect(first.problems.map(\.line) == [2, 7])
        #expect(first.problems.map(\.message) == ["bad", "worse"])
        #expect(second.problems.isEmpty)
    }

    @Test func validFileShowsSuccessWithoutAReport() async throws {
        let workspace = try TestCore.workspace("check-ok")
        try TestDirectory.write("{}", to: "valid.json", in: workspace.url)
        let model = FilesModel(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        model.feedback = feedback
        model.navigate(to: [workspace.relative])
        await model.checkFormat("valid.json")
        #expect(model.validationReport == nil)
        #expect(feedback.toast?.kind == .success)
        #expect(feedback.toast?.title == L10n.t("native.files.validationOK", ["name": "valid.json"]))
    }

    @Test func unsupportedFileShowsWarningWithoutReadingIt() async {
        let model = FilesModel(serverID: "missing-check-format")
        let feedback = FeedbackCenter()
        model.feedback = feedback
        await model.checkFormat("missing.bin")
        #expect(model.validationReport == nil)
        #expect(feedback.toast?.kind == .warning)
        #expect(feedback.toast?.title == L10n.t("native.files.validationUnsupported", ["name": "missing.bin"]))
    }

    @Test func syntaxAndReadProblemsProduceReports() async throws {
        let workspace = try TestCore.workspace("check-problems")
        try TestDirectory.write("{\n  \"broken\": ]\n}", to: "broken.json", in: workspace.url)
        let model = FilesModel(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        model.feedback = feedback
        model.navigate(to: [workspace.relative])
        await model.checkFormat("broken.json")
        let syntax = try #require(model.validationReport)
        #expect(syntax.name == "broken.json")
        #expect(!syntax.problems.isEmpty)
        #expect(syntax.problems.allSatisfy { $0.line > 0 && !$0.message.isEmpty })
        #expect(feedback.toast == nil)
        await model.checkFormat("missing.json")
        let read = try #require(model.validationReport)
        #expect(read.id != syntax.id)
        #expect(read.name == "missing.json")
        #expect(read.problems.count == 1)
        #expect(read.problems.first?.line == 1)
    }

    @Test func noFeedbackStillAllowsChecking() async throws {
        let workspace = try TestCore.workspace("check-no-feedback")
        try TestDirectory.write("{}", to: "valid.json", in: workspace.url)
        let model = FilesModel(serverID: TestCore.serverID)
        model.navigate(to: [workspace.relative])
        await model.checkFormat("valid.json")
        await model.checkFormat("unsupported.txt")
        #expect(model.validationReport == nil)
    }
}
