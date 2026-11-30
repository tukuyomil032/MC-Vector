// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("EditorLanguage")
struct EditorLanguageTests {
    @Test(arguments: [
        ("level.json", "JSON", "json", "json"),
        ("pack.mcmeta", "JSON", "json", "json"),
        ("paper.yml", "YAML", "yaml", "yaml"),
        ("paper.yaml", "YAML", "yaml", "yaml"),
        ("server.properties", "INI", "properties", "ini"),
        ("proxy.conf", "INI", "properties", "ini"),
        ("custom.cfg", "INI", "properties", "ini"),
        ("config.toml", "TOML", "toml", "toml"),
    ])
    func configFormatsAreDetectedFromTheLastExtension(
        fileName: String, displayName: String, format: String, highlight: String
    ) {
        let language = EditorLanguage.detect(fileName: fileName)
        #expect(language.displayName == displayName)
        #expect(language.format?.rawValue == format)
        if highlight == "ini" {
            #expect(language.highlighting == .ini)
        } else if case .treeSitter(_, let queries) = language.highlighting {
            #expect(queries.lowercased() == highlight)
        } else {
            Issue.record("Expected a tree-sitter highlighter for \(fileName)")
        }
    }

    @Test(arguments: [
        ("main.ts", "TypeScript"), ("main.tsx", "TypeScript"), ("main.js", "JavaScript"),
        ("main.jsx", "JavaScript"), ("main.rs", "Rust"), ("run.sh", "Shell"),
        ("run.bash", "Shell"), ("README.md", "Markdown"), ("plugin.py", "Python"),
        ("query.sql", "SQL"), ("theme.css", "CSS"), ("page.html", "HTML"), ("page.htm", "HTML"),
    ])
    func supportedCodeExtensionsSelectTheirLanguage(fileName: String, displayName: String) {
        let language = EditorLanguage.detect(fileName: fileName)
        #expect(language.displayName == displayName)
        #expect(language.format == nil)
        if case .treeSitter = language.highlighting {
            #expect(true)
        } else {
            Issue.record("Expected tree-sitter highlighting for \(fileName)")
        }
    }

    @Test(arguments: [("world.xml", "XML"), ("launch.bat", "BAT"), ("launch.cmd", "BAT"), ("module.lua", "Lua")])
    func supportedPlainModesDoNotClaimATreeSitterGrammar(fileName: String, displayName: String) {
        let language = EditorLanguage.detect(fileName: fileName)
        #expect(language.displayName == displayName)
        #expect(language.format == nil)
        #expect(language.highlighting == .none)
    }

    @Test func matchingIsCaseInsensitiveAndUsesOnlyTheLastExtension() {
        #expect(EditorLanguage.detect(fileName: "PAPER.YML").displayName == "YAML")
        #expect(EditorLanguage.detect(fileName: "config.json.bak").highlighting == .none)
        #expect(EditorLanguage.detect(fileName: "server.properties.old").format == nil)
    }

    @Test func unknownAndExtensionlessNamesUseTheLocalizedPlainTextMode() {
        let expected = L10n.t("files.editor.plainText")
        for fileName in ["README", ".gitignore", "archive.unknown"] {
            let language = EditorLanguage.detect(fileName: fileName)
            #expect(language.displayName == expected)
            #expect(language.format == nil)
            #expect(language.highlighting == .none)
        }
    }
}
