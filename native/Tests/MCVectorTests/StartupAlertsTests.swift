// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("StartupAlerts")
struct StartupAlertsTests {
    /// Every code the core's ErrorCode can send (`Self::X => "a.b"` in error.rs).
    static let coreCodes: [String] = {
        let url = TestDirectory.nativeDirectory
            .appendingPathComponent("../crates/mcvector-core/src/error.rs").standardizedFileURL
        guard let text = try? String(contentsOf: url, encoding: .utf8),
            let pattern = try? NSRegularExpression(pattern: #"Self::\w+\s*=>\s*"([a-z_]+\.[a-z_.]+)""#)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return Set(
            pattern.matches(in: text, range: range).compactMap { match in
                Range(match.range(at: 1), in: text).map { String(text[$0]) }
            }
        ).sorted()
    }()

    @Test func aCodeWithoutTextFallsBackToTheUnknownError() {
        // No .lproj in the test bundle: every lookup misses, as an unknown code would.
        let error = CoreError(code: "nope.nothing", message: "core text", retryable: false)
        #expect(error.uiText == L10n.t("error.unknown"))
    }

    @Test func theCoreCodesAreFound() {
        #expect(Self.coreCodes.count > 50)
        #expect(Self.coreCodes.contains("core.not_started"))
    }

    @Test func everyCoreErrorCodeHasTextInBothLanguages() {
        let missing = Self.coreCodes.filter { code in
            let entry = StringCatalog.entries["error.\(code)"]
            return entry?.english?.isEmpty != false || entry?.japanese?.isEmpty != false
        }
        #expect(missing.isEmpty, "error.<code> missing for \(missing)")
    }

    @Test func theUnknownErrorHasText() {
        #expect(StringCatalog.entries["error.unknown"]?.english?.isEmpty == false)
    }
}
