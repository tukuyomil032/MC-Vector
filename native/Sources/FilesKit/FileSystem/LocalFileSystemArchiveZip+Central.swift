// SPDX-License-Identifier: MIT

import Foundation

extension LocalFileSystemArchiveZip {
    struct EndRecord {
        let directoryEnd: Int
        let count: UInt64
        let size: UInt64
        let start: UInt64
    }

    struct CentralEntry {
        let rawName: Data
        let path: Path
        let flags: UInt16
        let method: UInt16
        let crc: UInt32
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localOffset: UInt64
        let hasZip64Sizes: Bool
    }

    typealias ExtraFields = [UInt16: [ArchiveZipReader]]

    static func findEndRecord(_ bytes: Data) throws -> EndRecord {
        guard bytes.count >= 22 else { throw invalid("The archive is too short to be a ZIP file.") }
        var result: EndRecord?
        for offset in stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1) {
            guard let found = try? readEnd(bytes, at: offset) else { continue }
            guard result == nil else { throw invalid("The archive end record is ambiguous.") }
            result = found
        }
        guard let result else { throw invalid("The archive end record is missing or malformed.") }
        return result
    }

    private static func readEnd(_ bytes: Data, at offset: Int) throws -> EndRecord? {
        var reader = ArchiveZipReader(bytes)
        try reader.skip(offset)
        guard try reader.read(UInt32.self) == 0x0605_4b50 else { return nil }
        guard try reader.read(UInt32.self) == 0 else {
            throw invalid("The ZIP end record is invalid or spans multiple disks.")
        }
        let diskCount = try reader.read(UInt16.self)
        let count = try reader.read(UInt16.self)
        let size = try reader.read(UInt32.self)
        let start = try reader.read(UInt32.self)
        let comment = Int(try reader.read(UInt16.self))
        guard diskCount == count, comment == reader.remaining else {
            throw invalid("The ZIP end record is malformed.")
        }

        if let zip64 = try? readZip64End(bytes, at: offset - 20) {
            guard count == .max || UInt64(count) == zip64.count,
                size == .max || UInt64(size) == zip64.size,
                start == .max || UInt64(start) == zip64.start
            else {
                throw invalid("The ZIP end records disagree.")
            }
            return zip64
        }
        guard count != .max, size != .max, start != .max else {
            throw invalid("The Zip64 end record is missing or malformed.")
        }
        return EndRecord(directoryEnd: offset, count: UInt64(count), size: UInt64(size), start: UInt64(start))
    }

    private static func readZip64End(_ bytes: Data, at locatorOffset: Int) throws -> EndRecord {
        var locator = ArchiveZipReader(bytes)
        try locator.skip(locatorOffset)
        guard try locator.read(UInt32.self) == 0x0706_4b50, try locator.read(UInt32.self) == 0,
            let start = Int(exactly: try locator.read(UInt64.self)), try locator.read(UInt32.self) == 1
        else {
            throw invalid("The Zip64 locator is malformed.")
        }

        var record = ArchiveZipReader(bytes)
        record = try record.section(locatorOffset)
        try record.skip(start)
        guard try record.read(UInt32.self) == 0x0606_4b50,
            let size = Int(exactly: try record.read(UInt64.self)), size >= 44, size == record.remaining
        else {
            throw invalid("The Zip64 end record has an invalid range.")
        }
        try record.skip(4)
        guard try record.read(UInt64.self) == 0 else { throw invalid("Multi-disk archives are not supported.") }
        let diskCount = try record.read(UInt64.self)
        let count = try record.read(UInt64.self)
        guard diskCount == count else { throw invalid("The Zip64 entry counts disagree.") }
        let directorySize = try record.read(UInt64.self)
        let directoryOffset = try record.read(UInt64.self)
        return EndRecord(directoryEnd: start, count: count, size: directorySize, start: directoryOffset)
    }

    static func readCentralDirectory(
        _ bytes: Data, end: EndRecord, limits: LocalFileSystemArchiveLimits, check: () throws -> Void
    ) throws -> [CentralEntry] {
        guard end.count <= UInt64(max(0, limits.maxEntries)) else {
            throw tooLarge("The archive has too many entries.")
        }
        guard let start = Int(exactly: end.start), let size = Int(exactly: end.size),
            start <= end.directoryEnd, size == end.directoryEnd - start
        else {
            throw invalid("The central directory range is invalid.")
        }
        let count = Int(end.count)
        guard count <= size / 46 else {
            throw invalid("The central directory cannot contain the declared number of entries.")
        }

        var reader = ArchiveZipReader(bytes)
        try reader.skip(start)
        var directory = try reader.section(size)
        var result: [CentralEntry] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            if index.isMultiple(of: 128) { try check() }
            result.append(try readCentralEntry(from: &directory, limits: limits))
        }
        guard directory.remaining == 0 else {
            throw invalid("The central directory has unrecognized trailing records.")
        }
        return result
    }

    private static func readCentralEntry(
        from reader: inout ArchiveZipReader, limits: LocalFileSystemArchiveLimits
    ) throws -> CentralEntry {
        guard try reader.read(UInt32.self) == 0x0201_4b50 else {
            throw invalid("A central directory entry is malformed.")
        }
        let creator = try reader.read(UInt16.self)
        try reader.skip(2)
        let flags = try reader.read(UInt16.self)
        let method = try reader.read(UInt16.self)
        try reader.skip(4)
        let crc = try reader.read(UInt32.self)
        let compressed = try reader.read(UInt32.self)
        let uncompressed = try reader.read(UInt32.self)
        let nameLength = Int(try reader.read(UInt16.self))
        let extraLength = Int(try reader.read(UInt16.self))
        let commentLength = Int(try reader.read(UInt16.self))
        let disk = try reader.read(UInt16.self)
        try reader.skip(2)
        let external = try reader.read(UInt32.self)
        let offset = try reader.read(UInt32.self)
        var fields = try reader.section(nameLength + extraLength + commentLength)
        guard nameLength > 0 else { throw invalid("An archive path is empty.") }
        guard nameLength <= limits.maxPathBytes else {
            throw tooLarge("An archive path exceeds the configured limit.")
        }
        let rawName = try fields.data(nameLength)
        let extra = try readExtraFields(fields.section(extraLength))
        try validateExtraFields(extra)
        try validateCompression(flags: flags, method: method)

        var zip64 = try zip64Field(
            extra,
            required: compressed == .max || uncompressed == .max
                || offset == .max || disk == .max)
        let expanded = try zip64Value(uncompressed, field: &zip64)
        let packed = try zip64Value(compressed, field: &zip64)
        let localOffset = try zip64Value(offset, field: &zip64)
        let diskNumber = disk == .max ? try zip64.read(UInt32.self) : UInt32(disk)
        guard zip64.remaining == 0 else { throw invalid("A Zip64 central field has an unexpected length.") }
        guard diskNumber == 0 else { throw invalid("Multi-disk archives are not supported.") }
        let path = try parsePath(rawName: rawName, extra: extra, limits: limits)
        try validateUnixKind(creator: creator, external: external, isDirectory: path.isDirectory)
        return CentralEntry(
            rawName: rawName, path: path, flags: flags, method: method, crc: crc,
            compressedSize: packed, uncompressedSize: expanded, localOffset: localOffset,
            hasZip64Sizes: compressed == .max || uncompressed == .max
        )
    }

    private static func validateCompression(flags: UInt16, method: UInt16) throws {
        guard flags & 0x2041 == 0 else { throw invalid("Encrypted archive entries are not allowed.") }
        guard flags & ~UInt16(0x080e) == 0 else { throw invalid("An archive entry uses unsupported ZIP flags.") }
        guard method == 0 || method == 8 else { throw invalid("The archive uses an unsupported compression method.") }
    }

    static func readExtraFields(_ section: ArchiveZipReader) throws -> ExtraFields {
        var reader = section
        var fields: ExtraFields = [:]
        while reader.remaining > 0 {
            let kind = try reader.read(UInt16.self)
            let length = Int(try reader.read(UInt16.self))
            fields[kind, default: []].append(try reader.section(length))
        }
        return fields
    }

    static func zip64Field(_ fields: ExtraFields, required: Bool) throws -> ArchiveZipReader {
        guard let values = fields[1] else {
            guard !required else { throw invalid("A Zip64 entry is missing required fields.") }
            return ArchiveZipReader(Data())
        }
        guard values.count == 1 else { throw invalid("An entry has duplicate Zip64 fields.") }
        return values[0]
    }

    static func zip64Value(_ value: UInt32, field: inout ArchiveZipReader) throws -> UInt64 {
        value == .max ? try field.read(UInt64.self) : UInt64(value)
    }
}
