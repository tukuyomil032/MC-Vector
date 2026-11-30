// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// The rename prompt's text handling (PromptSheet in FeedbackHost.swift).
@Suite("FeedbackHost")
struct FeedbackHostTests {
    private func selected(_ value: String) -> String {
        String(value[PromptSheet.baseName(of: value)])
    }

    @Test func theExtensionIsLeftOutOfTheSelection() {
        #expect(selected("server.properties") == "server")
        #expect(selected("backup.tar.gz") == "backup.tar")
    }

    @Test func aNameWithoutAnExtensionIsSelectedWhole() {
        #expect(selected("eula") == "eula")
        #expect(selected("") == "")
    }

    @Test func aDotfileIsSelectedWhole() {
        #expect(selected(".env") == ".env")
        #expect(selected(".gitignore") == ".gitignore")
    }

    @Test func aDotfileWithAnExtensionLeavesTheExtensionOut() {
        #expect(selected(".config.yml") == ".config")
    }

    @Test func aBlankValueIsIgnored() {
        #expect(PromptSheet.submission("  \n", validate: nil) == .ignored)
    }

    @Test func theValueIsTrimmedWhenAccepted() {
        #expect(PromptSheet.submission("  new.txt ", validate: nil) == .accepted("new.txt"))
    }

    @Test func theValidatorSeesTheTrimmedValue() {
        let submission = PromptSheet.submission(" a/b ") { $0.contains("/") ? "no slashes: \($0)" : nil }
        #expect(submission == .invalid("no slashes: a/b"))
    }

    @Test func aValidatorThatPassesAccepts() {
        #expect(PromptSheet.submission("ok", validate: { _ in nil }) == .accepted("ok"))
    }
}
