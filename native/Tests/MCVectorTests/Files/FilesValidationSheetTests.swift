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
        let host = FilesHost(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        host.feedback = feedback
        host.model.navigate(to: [workspace.relative])
        await host.checkFormat("valid.json")
        #expect(host.validationReport == nil)
        #expect(feedback.toast?.kind == .success)
        #expect(feedback.toast?.title == L10n.t("native.files.validationOK", ["name": "valid.json"]))
    }

    @Test func unsupportedFileShowsWarningWithoutReadingIt() async {
        let host = FilesHost(serverID: "missing-check-format")
        let feedback = FeedbackCenter()
        host.feedback = feedback
        await host.checkFormat("missing.bin")
        #expect(host.validationReport == nil)
        #expect(feedback.toast?.kind == .warning)
        #expect(feedback.toast?.title == L10n.t("native.files.validationUnsupported", ["name": "missing.bin"]))
    }

    @Test func syntaxAndReadProblemsProduceReports() async throws {
        let workspace = try TestCore.workspace("check-problems")
        try TestDirectory.write("{\n  \"broken\": ]\n}", to: "broken.json", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        host.feedback = feedback
        host.model.navigate(to: [workspace.relative])
        await host.checkFormat("broken.json")
        let syntax = try #require(host.validationReport)
        #expect(syntax.name == "broken.json")
        #expect(!syntax.problems.isEmpty)
        #expect(syntax.problems.allSatisfy { $0.line > 0 && !$0.message.isEmpty })
        #expect(feedback.toast == nil)
        await host.checkFormat("missing.json")
        let read = try #require(host.validationReport)
        #expect(read.id != syntax.id)
        #expect(read.name == "missing.json")
        #expect(read.problems.count == 1)
        #expect(read.problems.first?.line == 1)
    }

    @Test func noFeedbackStillAllowsChecking() async throws {
        let workspace = try TestCore.workspace("check-no-feedback")
        try TestDirectory.write("{}", to: "valid.json", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        host.model.navigate(to: [workspace.relative])
        await host.checkFormat("valid.json")
        await host.checkFormat("unsupported.txt")
        #expect(host.validationReport == nil)
    }
}
