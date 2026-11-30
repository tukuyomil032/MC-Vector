// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("FeedbackCenter")
@MainActor
struct FeedbackCenterTests {
    // MARK: Toasts

    @Test func aToastShowsAndANewOneReplacesIt() {
        let feedback = FeedbackCenter()
        feedback.toast(.info, "one")
        let first = feedback.toast
        feedback.toast(.success, "two")
        #expect(feedback.toast?.title == "two")
        #expect(feedback.toast?.kind == .success)
        #expect(feedback.toast?.id != first?.id)
    }

    @Test func dismissingRemovesTheToast() {
        let feedback = FeedbackCenter()
        feedback.toast(.error, "bad")
        feedback.dismissToast()
        #expect(feedback.toast == nil)
    }

    @Test func anInfoToastFadesAfterAboutTwoAndAHalfSeconds() async throws {
        let feedback = FeedbackCenter()
        feedback.toast(.info, "short")
        try await Task.sleep(for: .seconds(2))
        #expect(feedback.toast != nil)
        // Under a full parallel run the main actor can be late: allow up to 3 s more.
        let deadline = ContinuousClock.now + .seconds(3)
        while feedback.toast != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(feedback.toast == nil)
    }

    @Test func aWarningStaysLongerThanAnInfo() async throws {
        let feedback = FeedbackCenter()
        feedback.toast(.warning, "longer")
        try await Task.sleep(for: .seconds(3))
        #expect(feedback.toast != nil)
    }

    @Test func aReplacedToastDoesNotClearItsReplacement() async throws {
        let feedback = FeedbackCenter()
        feedback.toast(.info, "first")
        try await Task.sleep(for: .seconds(2))
        feedback.toast(.error, "second")
        try await Task.sleep(for: .seconds(1))
        #expect(feedback.toast?.title == "second")
    }

    @Test func eachKindHasItsSymbol() {
        // One test, not arguments: the kinds belong to a main-actor class.
        #expect(FeedbackCenter.ToastKind.success.symbol == "checkmark.circle.fill")
        #expect(FeedbackCenter.ToastKind.info.symbol == "info.circle.fill")
        #expect(FeedbackCenter.ToastKind.warning.symbol == "exclamationmark.triangle.fill")
        #expect(FeedbackCenter.ToastKind.error.symbol == "xmark.octagon.fill")
    }

    // MARK: Confirm

    @Test func confirmResolvesWithTheAnswer() async {
        let feedback = FeedbackCenter()
        async let answer = feedback.confirm(title: "Delete?", description: "d", isDanger: true)
        let title = await FeedbackDriver.confirm(feedback, accept: true)
        #expect(title == "Delete?")
        #expect(await answer)
        #expect(feedback.modal == nil)
    }

    @Test func confirmCancelledResolvesFalse() async {
        let feedback = FeedbackCenter()
        async let answer = feedback.confirm(title: "Sure?")
        await FeedbackDriver.confirm(feedback, accept: false)
        #expect(await answer == false)
    }

    @Test func confirmUsesDefaultLabelsWhenNoneAreGiven() async {
        let feedback = FeedbackCenter()
        async let answer = feedback.confirm(title: "t")
        while feedback.modal == nil { await Task.yield() }
        if case .confirm(let request) = feedback.modal {
            #expect(request.confirmLabel == L10n.t("common.confirm"))
            #expect(request.cancelLabel == L10n.t("common.cancel"))
            #expect(!request.isDanger)
        } else {
            Issue.record("expected a confirmation")
        }
        feedback.finishConfirm(true)
        _ = await answer
    }

    // MARK: Prompt

    @Test func promptResolvesWithTheValue() async {
        let feedback = FeedbackCenter()
        async let value = feedback.prompt(
            title: "Rename", label: "Name", defaultValue: "a.txt", selectsBaseName: true)
        let request = await FeedbackDriver.prompt(feedback, with: "b.txt")
        #expect(request?.defaultValue == "a.txt")
        #expect(request?.selectsBaseName == true)
        #expect(request?.confirmLabel == L10n.t("common.save"))
        #expect(await value == "b.txt")
    }

    @Test func promptCancelledResolvesNil() async {
        let feedback = FeedbackCenter()
        async let value = feedback.prompt(title: "t", label: "l")
        await FeedbackDriver.prompt(feedback, cancel: true)
        #expect(await value == nil)
    }

    @Test func promptKeepsItsValidator() async {
        let feedback = FeedbackCenter()
        async let value = feedback.prompt(title: "t", label: "l", validate: { $0.isEmpty ? "empty" : nil })
        while feedback.modal == nil { await Task.yield() }
        if case .prompt(let request) = feedback.modal {
            #expect(request.validate?("") == "empty")
            #expect(request.validate?("x") == nil)
        }
        feedback.finishPrompt("x")
        _ = await value
    }

    // MARK: One modal at a time

    @Test func aNewRequestCancelsTheOneShowing() async {
        let feedback = FeedbackCenter()
        async let first = feedback.confirm(title: "first")
        while feedback.modal == nil { await Task.yield() }
        async let second = feedback.prompt(title: "second", label: "l")
        #expect(await first == false)
        await FeedbackDriver.prompt(feedback, with: "ok")
        #expect(await second == "ok")
    }

    @Test func anErrorReplacesAPromptWhichResolvesNil() async {
        let feedback = FeedbackCenter()
        async let value = feedback.prompt(title: "t", label: "l")
        while feedback.modal == nil { await Task.yield() }
        feedback.showError("Failed", message: "why")
        #expect(await value == nil)
        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == "Failed")
        #expect(error?.message == "why")
        #expect(feedback.modal == nil)
    }

    @Test func finishingTheWrongKindLeavesNothingBehind() {
        let feedback = FeedbackCenter()
        feedback.showError("e")
        feedback.finishConfirm(true)
        #expect(feedback.modal == nil)
    }

    @Test func finishingWithNothingShowingDoesNothing() {
        let feedback = FeedbackCenter()
        feedback.finishConfirm(true)
        feedback.finishPrompt("x")
        feedback.finishError()
        #expect(feedback.modal == nil)
    }

    @Test func modalIDsFollowTheirRequests() {
        let feedback = FeedbackCenter()
        feedback.showError("e")
        if case .error(let request) = feedback.modal {
            #expect(feedback.modal?.id == request.id)
        } else {
            Issue.record("expected an error")
        }
        feedback.finishError()
    }
}
