// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorAssistant
import Testing

@testable import AIAssistantCore

struct ContextRebuilderTests {
    @Test func recentTurnsStayVerbatimAndEarlierMessagesAreShortened() {
        let older = UUID()
        let previous = UUID()
        let latest = UUID()
        let recentText = "  Latest request\n\n" + String(repeating: "👩🏽‍💻", count: 300) + "  "
        var tool = ToolCall(kind: .mcp, title: "Restart server")
        tool.finish(.completed)
        let earlierText = "Earlier request " + String(repeating: "x", count: 600)
        let timeline = [
            TimelineItem(turnID: older, content: .user(UserMessage(text: earlierText))),
            TimelineItem(turnID: previous, content: .assistant(AssistantMessage(text: "Some earlier answer."))),
            TimelineItem(turnID: previous, content: .tool(tool)),
            TimelineItem(turnID: latest, content: .user(UserMessage(text: recentText))),
        ]

        let prompt = ContextRebuilder.prompt(from: timeline, characterBudget: 800)
        #expect(prompt.count <= 800)
        #expect(prompt.contains("Earlier request"))
        #expect(!prompt.contains(String(repeating: "x", count: 300)))
        #expect(prompt.contains("Some earlier answer."))
        #expect(prompt.contains("Tool already executed. Do not rerun: Restart server"))
        #expect(prompt.hasSuffix(recentText))
    }

    @Test func strictBudgetIncludesHeaderAndUnicodeClusters() {
        let timeline = [
            TimelineItem(
                turnID: UUID(),
                content: .user(UserMessage(text: String(repeating: "👩🏽‍💻", count: 500))))
        ]
        for budget in [-1, 0, 1, 15, 200, 450] {
            let prompt = ContextRebuilder.prompt(from: timeline, characterBudget: budget)
            #expect(prompt.count <= max(0, budget))
        }
        #expect(ContextRebuilder.prompt(from: timeline, characterBudget: 450).contains("User: 👩🏽‍💻"))
    }
}
