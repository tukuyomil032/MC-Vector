// SPDX-License-Identifier: MIT

import Foundation

extension LocalFileSystemArchiveZip {
    struct Path {
        let rawComponents: [String]
        let components: [String]
        let isDirectory: Bool
    }

    private struct SeenPath {
        let name: String
        let rawName: String
        let kind: Entry
        let explicit: Bool
    }

    static func validateEntries(
        _ entries: [CentralEntry], bytes: Data, centralOffset: Int, limits: LocalFileSystemArchiveLimits,
        check: () throws -> Void
    ) throws -> [String: Entry] {
        var foldedPaths: [String: SeenPath] = [:]
        var localRanges: [Range<Int>] = []
        localRanges.reserveCapacity(entries.count)
        var compressedTotal: UInt64 = 0
        var uncompressedTotal: UInt64 = 0
        var localBytes = ArchiveZipReader(bytes)
        localBytes = try localBytes.section(centralOffset)
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 128) { try check() }
            try validateSizes(
                entry, limits: limits, compressedTotal: &compressedTotal, uncompressedTotal: &uncompressedTotal
            )
            try addPath(entry, limits: limits, folded: &foldedPaths)
            localRanges.append(try validateLocalRecord(entry, bytes: localBytes))
        }
        try check()
        try validateLocalCoverage(localRanges, centralOffset: centralOffset)
        return foldedPaths.values.reduce(into: [:]) { paths, path in
            paths[path.name] = path.kind
        }
    }

    static func parsePath(
        rawName: Data,
        extra: ExtraFields,
        limits: LocalFileSystemArchiveLimits
    ) throws -> Path {
        guard let decoded = String(bytes: rawName, encoding: .utf8), !decoded.isEmpty else {
            throw invalid("An archive path is not valid UTF-8.")
        }
        if let override = try unicodePathOverride(rawName: rawName, extra: extra), override != decoded {
            throw invalid("A Unicode path field changes the entry name.")
        }
        guard rawName.first != 0x2F, !rawName.contains(0x5C), !rawName.contains(0x3A),
            !decoded.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else {
            throw invalid("An archive path contains an unsafe character.")
        }

        let isDirectory = rawName.last == 0x2F
        let content = isDirectory ? rawName.dropLast() : rawName[...]
        let parts = content.split(separator: 0x2F, omittingEmptySubsequences: false)
        guard parts.count <= max(0, limits.maxDepth) else {
            throw tooLarge("An archive path exceeds the configured nesting limit.")
        }
        var rawComponents: [String] = []
        var components: [String] = []
        for part in parts {
            guard let component = String(bytes: part, encoding: .utf8), !component.isEmpty else {
                throw invalid("An archive path contains an empty or invalid component.")
            }
            guard component != ".", component != ".." else {
                throw invalid("An archive path contains an unsafe component.")
            }
            guard component.utf8.count <= max(0, limits.maxComponentBytes) else {
                throw tooLarge("An archive path component exceeds the configured limit.")
            }
            let normalized = component.precomposedStringWithCanonicalMapping
            guard normalized.utf8.count <= max(0, limits.maxComponentBytes) else {
                throw tooLarge("A normalized archive path component exceeds the configured limit.")
            }
            rawComponents.append(component)
            components.append(normalized)
        }
        return Path(rawComponents: rawComponents, components: components, isDirectory: isDirectory)
    }

    static func unicodePathOverride(
        rawName: Data,
        extra: ExtraFields
    ) throws -> String? {
        guard let fields = extra[0x7075] else { return nil }
        guard fields.count == 1 else { throw invalid("An entry has duplicate Unicode path fields.") }
        var field = fields[0]
        guard try field.read(UInt8.self) == 1,
            try field.read(UInt32.self) == crc32(rawName),
            let value = String(bytes: try field.data(field.remaining), encoding: .utf8)
        else {
            throw invalid("A Unicode path field is malformed or has a bad CRC.")
        }
        return value
    }

    static func validateExtraFields(_ fields: ExtraFields) throws {
        if let asiFields = fields[0x756e], !asiFields.isEmpty {
            throw invalid("ASi Unix metadata is not supported in archive entries.")
        }
        if let unixFields = fields[0x000d] {
            guard unixFields.count == 1, unixFields[0].remaining == 12 else {
                throw invalid("Unix link metadata is not allowed in archive entries.")
            }
        }
    }

    static func validateUnixKind(creator: UInt16, external: UInt32, isDirectory: Bool) throws {
        let host = creator >> 8
        let mode = UInt16(truncatingIfNeeded: external >> 16)
        let kind = mode & 0o170000
        if host == 3 || kind != 0 {
            guard kind == 0 || kind == 0o100000 || kind == 0o040000 else {
                throw invalid("Unix links and special files are not allowed in archives.")
            }
            guard kind == 0 || (kind == 0o040000) == isDirectory else {
                throw invalid("The Unix entry type conflicts with its archive path.")
            }
        }
        if (host == 0 || host == 10) && external & 0x0000_0400 != 0 {
            throw invalid("Reparse-point archive entries are not allowed.")
        }
        if external & 0x0000_0010 != 0, !isDirectory {
            throw invalid("The DOS directory flag conflicts with the archive path.")
        }
        if host == 0 && external & 0x0000_0008 != 0 && !isDirectory {
            throw invalid("A volume label cannot be an archive file.")
        }
    }

    private static func validateSizes(
        _ entry: CentralEntry,
        limits: LocalFileSystemArchiveLimits,
        compressedTotal: inout UInt64,
        uncompressedTotal: inout UInt64
    ) throws {
        guard entry.compressedSize <= limits.maxEntryCompressedBytes,
            entry.uncompressedSize <= limits.maxEntryBytes
        else {
            throw tooLarge("An archive entry exceeds the configured size limit.")
        }
        guard entry.method != 0 || entry.compressedSize == entry.uncompressedSize else {
            throw invalid("A stored archive entry has inconsistent sizes.")
        }
        guard !entry.path.isDirectory || entry.uncompressedSize == 0 else {
            throw invalid("Directory entries must not contain uncompressed file data.")
        }
        let compressed = compressedTotal.addingReportingOverflow(entry.compressedSize)
        let uncompressed = uncompressedTotal.addingReportingOverflow(entry.uncompressedSize)
        guard !compressed.overflow, !uncompressed.overflow,
            compressed.partialValue <= limits.maxArchiveBytes,
            uncompressed.partialValue <= limits.maxTotalBytes
        else {
            throw tooLarge("The archive exceeds the configured total size limit.")
        }
        guard
            !exceedsRatio(
                entry.uncompressedSize, compressed: entry.compressedSize,
                limit: limits.maxCompressionRatio),
            !exceedsRatio(
                uncompressed.partialValue, compressed: compressed.partialValue,
                limit: limits.maxCompressionRatio)
        else {
            throw tooLarge("The archive exceeds the compression ratio limit.")
        }
        compressedTotal = compressed.partialValue
        uncompressedTotal = uncompressed.partialValue
    }

    private static func exceedsRatio(_ uncompressed: UInt64, compressed: UInt64, limit: UInt64) -> Bool {
        guard uncompressed > 0 else { return false }
        guard compressed > 0 else { return true }
        let quotient = uncompressed / compressed
        return quotient > limit || (quotient == limit && uncompressed % compressed != 0)
    }

    private static func addPath(
        _ entry: CentralEntry,
        limits: LocalFileSystemArchiveLimits,
        folded: inout [String: SeenPath]
    ) throws {
        var name = ""
        var rawName = ""
        var key = ""
        for (index, component) in entry.path.components.enumerated() {
            let separator = index == 0 ? "" : "/"
            name += separator + component
            rawName += separator + entry.path.rawComponents[index]
            key += separator + foldedComponent(component)
            let isLeaf = index == entry.path.components.count - 1
            let kind: Entry = isLeaf && !entry.path.isDirectory ? .file(entry.uncompressedSize) : .directory
            if let old = folded[key] {
                guard old.name.utf8.elementsEqual(name.utf8), old.rawName.utf8.elementsEqual(rawName.utf8) else {
                    throw invalid("Archive paths collide after case folding or Unicode normalization.")
                }
                guard old.kind == .directory, kind == .directory else {
                    throw invalid("Archive paths collide or use a file as a folder.")
                }
                guard isLeaf else { continue }
                guard !old.explicit else { throw invalid("An archive contains a duplicate path.") }
            }
            folded[key] = SeenPath(name: name, rawName: rawName, kind: kind, explicit: isLeaf)
            if folded.count > max(0, limits.maxEntries) {
                throw tooLarge("The archive has too many explicit and inferred paths.")
            }
        }
    }

    private static func foldedComponent(_ value: String) -> String {
        value.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .precomposedStringWithCanonicalMapping
    }
}

private func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xffff_ffff
    for byte in data {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1
        }
    }
    return crc ^ 0xffff_ffff
}
