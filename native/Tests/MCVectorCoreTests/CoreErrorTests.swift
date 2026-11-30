// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

@Suite("CoreError")
struct CoreErrorTests {
    @Test func mapsFfiErrorFields() {
        let error = CoreError(FfiError.Core(code: "lock.unavailable", message: "m", retryable: false))
        #expect(error == CoreError(code: "lock.unavailable", message: "m", retryable: false))
    }

    @Test func localizationKeyPrefixesCode() {
        let error = CoreError(code: "registry.read_failed", message: "m", retryable: true)
        #expect(error.localizationKey == "error.registry.read_failed")
    }

    @Test func unknownCodeFallsBackToCoreMessageWithoutStrings() {
        // The test bundle has no Localizable.strings, so the core message is the fallback.
        let error = CoreError(code: "nope.nothing", message: "plain message", retryable: false)
        #expect(error.localizedText(bundle: Bundle(for: BundleToken.self)) == "plain message")
    }

    @Test func unexpectedWrapsForeignErrors() {
        struct Foreign: Error {}
        #expect(CoreError.unexpected(Foreign()).code == "internal.unknown")
    }

    // "core.not_started" before start() is tested in Rust (mcvector-ffi lib.rs):
    // the test process starts the core for the core-backed tests (TestCore),
    // so the order of suites would decide whether it had started here.
}

private final class BundleToken {}
