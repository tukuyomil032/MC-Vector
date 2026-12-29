// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

/// Every source file has its mirrored test file
/// (Sources/<Module>/<path>/Foo.swift → Tests/<Module>Tests/<path>/FooTests.swift),
/// or is listed in Tests/untested-sources.txt with the reason it has none.
/// A new file without tests fails here.
@Suite("Test layout")
struct TestLayoutTests {
    static let native = TestDirectory.nativeDirectory
    /// Generated bindings, DEBUG-only tooling and the GlassIntroKit copy are not app code.
    /// What MC-Vector added to that copy is tested in GlassIntroKitTests.
    static let skipped = [
        "MCVectorCore/Generated/", "MCVector/Playground/", "MCVector/Capture/", "GlassIntroKit/",
    ]

    /// Paths under Sources/ (e.g. "MCVector/Files/FilesHost.swift").
    static let sources: [String] = {
        let root = native.appendingPathComponent("Sources")
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { String($0.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)) }
            .filter { path in !skipped.contains { path.hasPrefix($0) } }
            .sorted()
    }()

    /// Allowed exceptions: "path  # reason" per line.
    static let exceptions: [String: String] = {
        let url = native.appendingPathComponent("Tests/untested-sources.txt")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").reduce(into: [:]) { result, line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return }
            let parts = trimmed.components(separatedBy: "#")
            result[parts[0].trimmingCharacters(in: .whitespaces)] =
                parts.dropFirst().joined(separator: "#").trimmingCharacters(in: .whitespaces)
        }
    }()

    static func testPath(for source: String) -> String {
        let module = source.prefix { $0 != "/" }
        let rest = source.dropFirst(module.count + 1).dropLast(".swift".count)
        return "Tests/\(module)Tests/\(rest)Tests.swift"
    }

    static func hasTest(_ source: String) -> Bool {
        FileManager.default.fileExists(atPath: native.appendingPathComponent(testPath(for: source)).path)
    }

    @Test func theSourcesAreFound() {
        #expect(Self.sources.count > 150)
        #expect(Self.sources.contains("MCVector/Files/FilesHost.swift"))
    }

    @Test func theMirrorPathIsDerivedFromTheSourcePath() {
        #expect(
            Self.testPath(for: "MCVector/Files/FilesActions+Undo.swift")
                == "Tests/MCVectorTests/Files/FilesActions+UndoTests.swift")
        #expect(Self.testPath(for: "MCPKit/MCPKit.swift") == "Tests/MCPKitTests/MCPKitTests.swift")
    }

    @Test func everySourceHasATestOrAReason() {
        let missing = Self.sources.filter { !Self.hasTest($0) && Self.exceptions[$0] == nil }
        #expect(missing.isEmpty, "add a mirrored test file for: \(missing)")
    }

    @Test func everyExceptionGivesAReason() {
        let unexplained = Self.exceptions.filter { $0.value.isEmpty }.map(\.key).sorted()
        #expect(unexplained.isEmpty, "explain why these have no tests: \(unexplained)")
    }

    @Test func exceptionsAreRemovedOnceTestsExistOrTheFileIsGone() {
        let stale = Self.exceptions.keys.filter { Self.hasTest($0) || !Self.sources.contains($0) }.sorted()
        #expect(stale.isEmpty, "remove from untested-sources.txt: \(stale)")
    }
}
