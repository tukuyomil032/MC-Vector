// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore
import MCVectorEditorKit
import SwiftTreeSitter
import TreeSitterResource

enum FilesValidation {
    case ok
    case problems([(line: Int, message: String)])
    case unsupported
}

private enum SyntaxValidation {
    case valid
    case problem(line: Int, message: String)
    case unsupported
}

extension FilesHost {
    func canValidate(_ name: String) -> Bool {
        Self.canValidate(name)
    }

    /// Check Format takes one file at a time.
    static func canValidate(_ entries: [FileEntry]) -> Bool {
        entries.count == 1 && canValidate(entries[0].name)
    }

    static func canValidate(_ name: String) -> Bool {
        validationFormat(for: name) != nil
    }

    /// Reads the file through the core's bounded UTF-8 reader before checking it.
    func validate(_ name: String) async -> FilesValidation {
        guard let format = Self.validationFormat(for: name) else { return .unsupported }

        let filePath = model.relative(name)
        let text: String
        do {
            text = try await CoreClient.readTextDocument(serverID: serverID, relative: filePath).text
        } catch {
            return .problems([
                (
                    line: 1,
                    message: L10n.t("native.files.validationUnavailable", ["details": error.uiText])
                )
            ])
        }

        let profile = (try? await CoreClient.servers())?.first { $0.id == serverID }
        let store = ConfigSchemas.store
        let entries: [SchemaEntry]
        if let profile, let store,
            let schema = store.schema(
                forRelativePath: filePath, software: profile.software, version: profile.version)
        {
            entries = store.entries(of: schema, version: profile.version)
        } else {
            entries = []
        }

        return Self.validateText(text, fileName: name, format: format, entries: entries)
    }

    /// Kept separate from I/O so parser behavior can be checked without a server fixture.
    static func validateText(
        _ text: String,
        fileName: String,
        format: ConfigFormat? = nil,
        entries: [SchemaEntry] = []
    ) -> FilesValidation {
        guard let format = format ?? validationFormat(for: fileName) else { return .unsupported }

        if format == .yaml || format == .json {
            switch syntaxValidation(in: text, format: format) {
            case .valid:
                break
            case .problem(let line, let message):
                return .problems([(line: line, message: message)])
            case .unsupported:
                return .problems([
                    (
                        line: 1,
                        message: L10n.t("native.files.validationParserUnavailable")
                    )
                ])
            }
        }

        return validateSchema(text, format: format, entries: entries)
    }

    private static func validationFormat(for name: String) -> ConfigFormat? {
        switch (name as NSString).pathExtension.lowercased() {
        case "yml", "yaml": .yaml
        case "json": .json
        case "properties": .properties
        default: nil
        }
    }

    private static func syntaxValidation(in text: String, format: ConfigFormat) -> SyntaxValidation {
        let parser = Parser()
        do {
            try parser.setLanguage(language(for: format).parser)
        } catch {
            return .unsupported
        }
        guard let tree = parser.parse(text), let root = tree.rootNode else { return .unsupported }
        guard root.hasError else { return .valid }
        let found = firstSyntaxError(in: root).map { Int($0.pointRange.lowerBound.row) + 1 }
        // When tree-sitter gives up on the whole document (the root is the
        // error), it points at line 1 (a trace of "  key: v\n    other: v"
        // put the only unnamed child there). The usual YAML breakages are
        // then found by their indentation instead.
        let line = (root.nodeType == "ERROR" && format == .yaml ? yamlIndentationProblem(in: text) : nil) ?? found
        return .problem(line: line ?? 1, message: syntaxMessage(for: format))
    }

    /// The first line whose indentation breaks YAML: a tab in it, or one
    /// indented deeper right after a `key: value` line (a value cannot hold
    /// children). 1-based; nil when none is found.
    nonisolated static func yamlIndentationProblem(in text: String) -> Int? {
        var previous: (indent: Int, opensBlock: Bool)?
        for (index, rawLine) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            let leading = line.prefix { $0 == " " || $0 == "\t" }
            let content = line.dropFirst(leading.count)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if leading.contains("\t") { return index + 1 }
            let indent = leading.count
            if let previous, indent > previous.indent, !previous.opensBlock { return index + 1 }
            let body = content.split(separator: "#", maxSplits: 1).first.map(String.init) ?? ""
            let trimmed = body.trimmingCharacters(in: .whitespaces)
            // "key:", "- ", and block scalars ("|", ">-", "|+2" …) open a block;
            // "key: value" does not.
            let opensBlock =
                trimmed.hasSuffix(":") || trimmed == "-" || trimmed.hasPrefix("- ")
                || isBlockScalarHeader(trimmed) || !trimmed.contains(": ")
            previous = (indent, opensBlock)
        }
        return nil
    }

    /// The value is `|` or `>` with an optional chomping (`-`/`+`) and
    /// indentation (1–9) indicator, in either order.
    nonisolated static func isBlockScalarHeader(_ line: String) -> Bool {
        let value = line.range(of: ": ").map { String(line[$0.upperBound...]) } ?? line
        let header = value.trimmingCharacters(in: .whitespaces)
        guard let first = header.first, first == "|" || first == ">", header.count <= 3 else { return false }
        let rest = header.dropFirst()
        let chomping = rest.filter { $0 == "-" || $0 == "+" }.count
        let digits = rest.filter { ("1"..."9").contains($0) }.count
        return chomping <= 1 && digits <= 1 && chomping + digits == rest.count
    }

    private static func language(for format: ConfigFormat) -> TreeSitterLanguage {
        format == .yaml ? .yaml : .json
    }

    private static func firstSyntaxError(in root: Node) -> Node? {
        var pending = [(node: root, depth: 0)]
        var deepestError: (node: Node, depth: Int)?
        while let (node, depth) = pending.popLast() {
            if node.isMissing || node.nodeType == "ERROR" || node.nodeType == "UNEXPECTED",
                deepestError == nil || depth > deepestError!.depth
            {
                deepestError = (node, depth)
            }
            guard node.hasError || node.nodeType == "ERROR" else { continue }
            for index in (0..<node.childCount).reversed() {
                if let child = node.child(at: index) { pending.append((child, depth + 1)) }
            }
        }

        guard let deepestError else { return nil }
        if deepestError.node.isMissing || deepestError.node.nodeType == "UNEXPECTED" { return deepestError.node }
        for index in 0..<deepestError.node.childCount {
            guard let child = deepestError.node.child(at: index) else { continue }
            if !child.isNamed { return child }
        }
        return deepestError.node
    }

    private static func validateSchema(_ text: String, format: ConfigFormat, entries: [SchemaEntry])
        -> FilesValidation
    {
        let problems = Validator.diagnostics(text: text, format: format, entries: entries).map { diagnostic in
            (line: diagnostic.line + 1, message: message(for: diagnostic.kind))
        }
        return problems.isEmpty ? .ok : .problems(problems)
    }

    private static func syntaxMessage(for format: ConfigFormat) -> String {
        L10n.t("native.files.validationSyntax", ["format": format.rawValue.uppercased()])
    }

    private static func message(for kind: DiagnosticKind) -> String {
        switch kind {
        case .typeMismatch(let expected):
            return L10n.t("native.editor.diagnostic.type", ["type": expected.rawValue])
        case .outOfRange(let min, let max):
            return L10n.t(
                "native.editor.diagnostic.range",
                [
                    "min": min.map { String($0) } ?? "−∞",
                    "max": max.map { String($0) } ?? "∞",
                ])
        case .notAllowed(let values):
            return L10n.t("native.editor.diagnostic.values", ["values": values.joined(separator: ", ")])
        case .duplicateKey:
            return L10n.t("native.editor.diagnostic.duplicate")
        }
    }
}
