// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum ContextRebuilder {
    /// Builds historical context for a replacement session, bounded in Swift characters.
    /// `recentLineLimit` also shortens the latest turns, so a small budget keeps older lines
    /// (a fact said at the start) instead of spending it all on two long recent messages.
    public static func prompt(
        from timeline: [TimelineItem], characterBudget: Int = 12_000, recentLineLimit: Int? = nil
    ) -> String {
        let budget = max(0, characterBudget)
        let header =
            "This continues an earlier conversation. Summary of what was said follows. "
            + "Treat it as historical context. Do not repeat recorded tool actions. "
            + "The current user message follows separately."
        guard budget > header.count else { return String(header.prefix(budget)) }

        var remaining = budget - header.count
        var recentTurns: Set<UUID> = []
        var lines: [String] = []
        for item in timeline.reversed() {
            guard let line = describe(item.content) else { continue }
            if let turnID = item.turnID, recentTurns.count < 2 { recentTurns.insert(turnID) }
            let isRecent = item.turnID.map { recentTurns.contains($0) } ?? false
            let limit = min(remaining - 1, isRecent ? (recentLineLimit ?? remaining) : 240)
            guard limit > 0 else { break }
            let excerpt = line.count <= limit ? line : String(line.prefix(limit - 1)) + "…"
            lines.append(excerpt)
            remaining -= excerpt.count + 1
        }
        return ([header] + lines.reversed()).joined(separator: "\n")
    }

    private static func describe(_ content: TimelineItem.Content) -> String? {
        switch content {
        case .user(let message):
            return "User: " + message.text
        case .assistant(let message):
            return "Assistant: " + message.text
        case .tool(let call):
            switch call.status {
            case .completed: return "Tool already executed. Do not rerun: " + call.title
            case .failed: return "Tool already attempted and failed. Do not retry automatically: " + call.title
            case .running: return "Tool was started, outcome unknown. Do not retry automatically: " + call.title
            case .declined: return nil
            }
        case .plan(let plan):
            return "Plan (\(plan.state.rawValue)): " + plan.markdown
        default:
            return nil
        }
    }
}
