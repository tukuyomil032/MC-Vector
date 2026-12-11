// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import MCPKit
import Testing

@testable import MCVectorAssistant

struct ToolArgumentsTests {
    @Test func readsStringsAndNumbers() throws {
        let arguments = try ToolArguments(
            .object(["name": .string("a"), "count": .int(5), "ratio": .double(7.0), "bad": .double(1.5)]))
        #expect(try arguments.string("name") == "a")
        #expect(try arguments.optionalInt("count", in: 1...10) == 5)
        #expect(try arguments.optionalInt("ratio", in: 1...10) == 7)
        #expect(try arguments.optionalInt("missing", in: 1...10) == nil)
        #expect(throws: ToolArgumentError.self) { try arguments.optionalInt("bad", in: 1...10) }
        #expect(throws: ToolArgumentError.self) { try arguments.optionalInt("count", in: 6...10) }
        #expect(throws: ToolArgumentError.self) { try arguments.string("count") }
    }

    @Test func nullArgumentsAreEmptyAndOtherShapesAreRejected() throws {
        let empty = try ToolArguments(.null)
        #expect(try empty.optionalString("x") == nil)
        #expect(throws: ToolArgumentError.self) { try ToolArguments(.array([])) }
    }

    @Test func scalarMapStringifiesScalars() throws {
        let arguments = try ToolArguments(
            .object([
                "changes": .object([
                    "motd": .string("Hi"), "max-players": .int(30), "pvp": .bool(false), "ratio": .double(2.5),
                    "view": .double(10),
                ])
            ]))
        #expect(
            try arguments.scalarMap("changes") == [
                "motd": "Hi", "max-players": "30", "pvp": "false", "ratio": "2.5", "view": "10",
            ])
        let nested = try ToolArguments(.object(["changes": .object(["a": .array([])])]))
        #expect(throws: ToolArgumentError.self) { try nested.scalarMap("changes") }
        let empty = try ToolArguments(.object(["changes": .object([:])]))
        #expect(throws: ToolArgumentError.self) { try empty.scalarMap("changes") }
    }

    @Test func convertsCoreJSONToMCPValues() {
        let json: JSONValue = .object(["a": .array([.int(1), .string("b"), .null, .bool(true), .double(1.5)])])
        #expect(MCPValue(json) == .object(["a": .array([.int(1), .string("b"), .null, .bool(true), .double(1.5)])]))
    }

    @Test func serverPathsStayInsideTheServerFolder() throws {
        #expect(try ServerPath.validated("plugins/Essentials/config.yml") == "plugins/Essentials/config.yml")
        for bad in ["", "/etc/passwd", "~/x", "../x", "a/../b", "a//b", "./a", "a\\b", "C:/x", "a/", "a/."] {
            #expect(throws: ToolArgumentError.self, "\(bad)") { try ServerPath.validated(bad) }
        }
    }

    @Test func executablesAndScriptsCannotBeWritten() throws {
        #expect(try ServerPath.validatedForWrite("bukkit.yml") == "bukkit.yml")
        for bad in ["start.sh", "plugins/Evil.jar", "run.BAT", "x.command"] {
            #expect(throws: ToolArgumentError.self, "\(bad)") { try ServerPath.validatedForWrite(bad) }
        }
    }

    @Test func fileNamesHaveNoSeparators() throws {
        #expect(try ServerPath.validatedFileName(" Essentials.jar ") == "Essentials.jar")
        for bad in ["", "..", "a/b.jar", "a\\b.jar"] {
            #expect(throws: ToolArgumentError.self, "\(bad)") { try ServerPath.validatedFileName(bad) }
        }
    }

    @Test func enumResultsBecomeJSONInsteadOfSwiftDescriptions() {
        #expect(
            toolValue(SampleOutcome.skipped(reason: .local))
                == .object(["kind": .string("skipped"), "reason": .string("local")]))
        #expect(
            toolValue(SampleOutcome.created("a.zip", 3))
                == .object(["kind": .string("created"), "value0": .string("a.zip"), "value1": .int(3)]))
        #expect(toolValue(SampleOutcome.cancelled) == .string("cancelled"))
    }
}

private enum SampleOutcome {
    enum Reason { case local }
    case skipped(reason: Reason)
    case created(String, Int)
    case cancelled
}
