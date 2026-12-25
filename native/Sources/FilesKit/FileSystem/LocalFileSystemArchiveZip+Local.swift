// SPDX-License-Identifier: MIT

import Foundation

extension LocalFileSystemArchiveZip {
    static func validateLocalRecord(_ entry: CentralEntry, bytes: ArchiveZipReader) throws -> Range<Int> {
        var reader = bytes
        guard let start = Int(exactly: entry.localOffset) else {
            throw invalid("A local file header offset is out of range.")
        }
        try reader.skip(start)
        guard try reader.read(UInt32.self) == 0x0403_4b50 else {
            throw invalid("A central directory entry has no matching local file header.")
        }
        try reader.skip(2)
        guard try reader.read(UInt16.self) == entry.flags, try reader.read(UInt16.self) == entry.method else {
            throw invalid("A local file header conflicts with its central directory entry.")
        }
        try reader.skip(4)
        let crc = try reader.read(UInt32.self)
        let compressed = try reader.read(UInt32.self)
        let uncompressed = try reader.read(UInt32.self)
        let nameLength = Int(try reader.read(UInt16.self))
        let extraLength = Int(try reader.read(UInt16.self))
        let name = try reader.data(nameLength)
        guard name == entry.rawName else { throw invalid("Local and central archive names do not match.") }
        let extra = try readExtraFields(reader.section(extraLength))
        try validateExtraFields(extra)
        if let override = try unicodePathOverride(rawName: name, extra: extra) {
            guard override == String(bytes: name, encoding: .utf8) else {
                throw invalid("A local Unicode path field changes the entry name.")
            }
        }

        let deferred = entry.flags & 8 != 0
        try validateLocalSizes(entry, crc: crc, compressed: compressed, uncompressed: uncompressed, extra: extra)
        guard let payloadSize = Int(exactly: entry.compressedSize) else {
            throw invalid("An archive entry's data range is invalid.")
        }
        try reader.skip(payloadSize)
        if deferred {
            let zip64 = entry.hasZip64Sizes || compressed == .max || uncompressed == .max
            reader = try readDescriptor(entry, from: reader, zip64: zip64)
        }
        return start..<reader.offset
    }

    private static func validateLocalSizes(
        _ entry: CentralEntry, crc: UInt32, compressed: UInt32, uncompressed: UInt32, extra: ExtraFields
    ) throws {
        var zip64 = try zip64Field(extra, required: compressed == .max || uncompressed == .max)
        let expanded = try zip64Value(uncompressed, field: &zip64)
        let packed = try zip64Value(compressed, field: &zip64)
        guard zip64.remaining == 0 else { throw invalid("A local Zip64 field has an unexpected length.") }

        let deferred = entry.flags & 8 != 0
        guard crc == entry.crc || (deferred && crc == 0),
            packed == entry.compressedSize || (deferred && packed == 0),
            expanded == entry.uncompressedSize || (deferred && expanded == 0)
        else {
            throw invalid("A local file header has inconsistent sizes or CRC.")
        }
    }

    private static func readDescriptor(
        _ entry: CentralEntry, from reader: ArchiveZipReader, zip64: Bool
    ) throws -> ArchiveZipReader {
        var signed = reader
        let hasSignature = (try? signed.read(UInt32.self)) == 0x0807_4b50
        if hasSignature, let end = try? matchDescriptor(entry, from: signed, zip64: zip64) {
            return end
        }
        return try matchDescriptor(entry, from: reader, zip64: zip64)
    }

    private static func matchDescriptor(
        _ entry: CentralEntry, from reader: ArchiveZipReader, zip64: Bool
    ) throws -> ArchiveZipReader {
        var reader = reader
        let crc = try reader.read(UInt32.self)
        let compressed = zip64 ? try reader.read(UInt64.self) : UInt64(try reader.read(UInt32.self))
        let uncompressed = zip64 ? try reader.read(UInt64.self) : UInt64(try reader.read(UInt32.self))
        guard crc == entry.crc, compressed == entry.compressedSize, uncompressed == entry.uncompressedSize else {
            throw invalid("An archive data descriptor conflicts with its central directory entry.")
        }
        return reader
    }

    static func validateLocalCoverage(_ ranges: [Range<Int>], centralOffset: Int) throws {
        var cursor = 0
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard range.lowerBound == cursor else {
                throw invalid("The archive has a hidden or overlapping local record.")
            }
            cursor = range.upperBound
        }
        guard cursor == centralOffset else {
            throw invalid("The archive contains local-only data outside the central directory.")
        }
    }
}
