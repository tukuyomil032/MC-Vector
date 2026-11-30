// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorCore

/// Runs a core call that must be refused. MCVectorTests starts the core in the
/// same test process, so a call made here may reach a started core. Use this
/// only for calls that refuse an unknown ID before any network access or write.
func expectRefused(
    _ work: () async throws -> Void,
    sourceLocation: SourceLocation = #_sourceLocation
) async {
    do {
        try await work()
        Issue.record("The core accepted a request it must refuse.", sourceLocation: sourceLocation)
    } catch {
        #expect(error is CoreError, sourceLocation: sourceLocation)
    }
}
