// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

@MainActor
struct ServerBindingTests {
    @Test func bindingReplacesTheServerAndItsControl() {
        let first = FakeServerControl()
        let binding = ServerBinding(serverID: nil, control: nil)
        #expect(binding.current.serverID == nil)
        #expect(binding.current.control == nil)

        binding.bind(serverID: "a", control: first)
        #expect(binding.current.serverID == "a")
        #expect(binding.current.control === first)

        binding.bind(serverID: "b", control: nil)
        #expect(binding.current.serverID == "b")
        #expect(binding.current.control == nil)
    }
}
