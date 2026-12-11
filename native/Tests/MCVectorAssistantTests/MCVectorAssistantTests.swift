// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

struct MCVectorAssistantTests {
    @Test func moduleLoads() {
        _ = MCVectorAssistant.self
    }
}
