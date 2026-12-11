// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import MCPKit

/// A tool call whose arguments are wrong. The message goes back to the model as the tool error.
struct ToolArgumentError: Error, LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension MCPValue {
    /// Converts the assistant core's JSON value (an approval's tool input) to the MCP value
    /// the tools parse, so a tool and its approval preview read the arguments the same way.
    init(_ json: JSONValue) {
        switch json {
        case .null: self = .null
        case .bool(let value): self = .bool(value)
        case .int(let value): self = .int(value)
        case .double(let value): self = .double(value)
        case .string(let value): self = .string(value)
        case .array(let values): self = .array(values.map(MCPValue.init))
        case .object(let values): self = .object(values.mapValues(MCPValue.init))
        }
    }

    /// A whole number, from an integer or an integral floating-point value.
    var wholeNumber: Int? {
        switch self {
        case .int(let value): value
        case .double(let value): value.isFinite && value == value.rounded() && abs(value) < 1e15 ? Int(value) : nil
        default: nil
        }
    }
}

/// Reads the arguments of one tool call.
struct ToolArguments: Sendable {
    let values: [String: MCPValue]

    init(_ arguments: MCPValue) throws {
        switch arguments {
        case .object(let values): self.values = values
        case .null: self.values = [:]
        default: throw ToolArgumentError("The arguments must be a JSON object.")
        }
    }

    func string(_ key: String) throws -> String {
        guard let value = values[key]?.stringValue else {
            throw ToolArgumentError("The \(key) argument must be a string.")
        }
        return value
    }

    func optionalString(_ key: String) throws -> String? {
        guard let value = values[key], value != .null else { return nil }
        guard let text = value.stringValue else { throw ToolArgumentError("The \(key) argument must be a string.") }
        return text
    }

    func optionalInt(_ key: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let value = values[key], value != .null else { return nil }
        guard let number = value.wholeNumber, range.contains(number) else {
            throw ToolArgumentError(
                "The \(key) argument must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        return number
    }

    /// An object of scalar values as strings (`update_server_properties.changes`).
    func scalarMap(_ key: String) throws -> [String: String] {
        guard let object = values[key]?.objectValue, !object.isEmpty else {
            throw ToolArgumentError("The \(key) argument must be a non-empty object.")
        }
        var result: [String: String] = [:]
        for (name, value) in object {
            switch value {
            case .string(let text): result[name] = text
            case .bool(let flag): result[name] = flag ? "true" : "false"
            case .int(let number): result[name] = String(number)
            case .double(let number):
                result[name] = number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
            default: throw ToolArgumentError("Property \(name) must have a string, number or boolean value.")
            }
        }
        return result
    }
}

/// Paths a tool may touch: relative to the server folder, nothing else.
enum ServerPath {
    /// File types a configuration tool never writes: they would run outside the approval.
    static let blockedWriteExtensions: Set<String> = [
        "jar", "sh", "bat", "cmd", "command", "exe", "dll", "dylib", "so", "ps1", "app", "scpt", "py", "pl", "rb",
    ]

    /// A normalized relative path, or an error that names the rule that failed.
    static func validated(_ path: String) throws -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard !trimmed.isEmpty,
            !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~"),
            !trimmed.contains("\\"), !trimmed.contains(":"), !trimmed.contains("\0"),
            !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else {
            throw ToolArgumentError(
                "The path must be relative to the server folder and contain no '..', '.', empty parts, '\\' or ':'.")
        }
        return trimmed
    }

    /// A path that may be written: validated, and not an executable or a script.
    static func validatedForWrite(_ path: String) throws -> String {
        let valid = try validated(path)
        let fileExtension = (valid as NSString).pathExtension.lowercased()
        guard !blockedWriteExtensions.contains(fileExtension) else {
            throw ToolArgumentError("Files of type .\(fileExtension) cannot be written by the assistant.")
        }
        return valid
    }

    /// A single file name inside a folder (an installed plugin).
    static func validatedFileName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != "..",
            !trimmed.contains("/"), !trimmed.contains("\\"), !trimmed.contains("\0")
        else {
            throw ToolArgumentError("The file_name argument must be a plain file name.")
        }
        return trimmed
    }
}

extension ToolArguments {
    var json: JSONValue { jsonValue(.object(values)) }
    func bool(_ key: String) throws -> Bool {
        guard case .bool(let value) = values[key] else {
            throw ToolArgumentError("The \(key) argument must be a boolean.")
        }
        return value
    }
    func strings(_ key: String) throws -> [String] {
        guard case .array(let values) = values[key], !values.isEmpty else {
            throw ToolArgumentError("The \(key) argument must be a non-empty array.")
        }
        return try values.map {
            guard case .string(let value) = $0 else { throw ToolArgumentError("Expected strings in \(key).") }
            return value
        }
    }
}

func jsonValue(_ value: MCPValue) -> JSONValue {
    switch value {
    case .null: .null
    case .bool(let flag): .bool(flag)
    case .int(let number): .int(number)
    case .double(let number): .double(number)
    case .string(let text): .string(text)
    case .array(let elements): .array(elements.map(jsonValue))
    case .object(let entries): .object(entries.mapValues(jsonValue))
    }
}

/// Structured tool results for UniFFI records, which do not conform to Codable.
func toolValue(_ value: Any) -> MCPValue {
    switch value {
    case let text as String: return .string(text)
    case let flag as Bool: return .bool(flag)
    case let number as Int: return .int(number)
    case let number as UInt64: return .int(Int(clamping: number))
    case let number as UInt32: return .int(Int(number))
    case let number as UInt16: return .int(Int(number))
    case let number as UInt8: return .int(Int(number))
    case let number as Int64: return .int(Int(clamping: number))
    default: break
    }
    let mirror = Mirror(reflecting: value)
    if mirror.displayStyle == .optional { return mirror.children.first.map { toolValue($0.value) } ?? .null }
    if mirror.displayStyle == .collection { return .array(mirror.children.map { toolValue($0.value) }) }
    if mirror.displayStyle == .struct {
        return .object(
            Dictionary(
                uniqueKeysWithValues: mirror.children.compactMap { child in
                    child.label.map { ($0, toolValue(child.value)) }
                }))
    }
    if mirror.displayStyle == .enum { return enumValue(value, mirror: mirror) }
    if let number = value as? Double { return .double(number) }
    return .string(String(describing: value))
}

/// An enum case as JSON: its name, or `{"kind": name, ...associated values}` (so an AI reads
/// `{"kind":"created","backupName":"a.zip"}` rather than Swift's own description).
private func enumValue(_ value: Any, mirror: Mirror) -> MCPValue {
    guard let payload = mirror.children.first, let name = payload.label else {
        return .string(String(describing: value))
    }
    var fields: [String: MCPValue] = ["kind": .string(name)]
    let inner = Mirror(reflecting: payload.value)
    if inner.displayStyle == .tuple {
        for (index, child) in inner.children.enumerated() {
            let label = child.label.flatMap { $0.hasPrefix(".") ? nil : $0 } ?? "value\(index)"
            fields[label] = toolValue(child.value)
        }
    } else {
        fields["value"] = toolValue(payload.value)
    }
    return .object(fields)
}
