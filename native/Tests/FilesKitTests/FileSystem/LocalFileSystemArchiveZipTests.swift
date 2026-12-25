// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveZipTests {
    @Test
    func acceptsAnEmptyArchive() throws {
        let root = try TestDirectory.make("archive-empty")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make([]).write(to: url)
        let paths = try LocalFileSystemArchiveZip.read(url, limits: .init(), check: {})
        #expect(paths.isEmpty)
    }
}

func expectInvalidArchive(_ url: URL) {
    do {
        _ = try LocalFileSystemArchiveZip.read(url, limits: .init(), check: {})
        Issue.record("Expected an invalid archive.")
    } catch let error as FilesError {
        #expect(error.code == .invalidArchive)
    } catch {
        Issue.record(error)
    }
}

enum ArchiveZipFixture {
    struct Entry {
        let name: String
        var data = Data()
        var method: UInt16 = 0
        var flags: UInt16 = 0
        var unixMode: UInt16 = 0
        var localName: String?
        var uncompressedSize: UInt32?
        var crc: UInt32?
        var descriptor = false
    }

    static func make(_ entries: [Entry], zip64: Bool = false) -> Data {
        var local = Data()
        var central = Data()
        for entry in entries {
            let name = Data(entry.name.utf8)
            let localName = Data((entry.localName ?? entry.name).utf8)
            let crc = entry.crc ?? crc32(entry.data)
            let size = UInt32(entry.data.count)
            let uncompressedSize = entry.uncompressedSize ?? size
            let offset = UInt32(local.count)
            let version: UInt16 = zip64 ? 45 : 20
            let flags = entry.flags | 0x0800 | (entry.descriptor ? 8 : 0)
            let sizeField = zip64 ? UInt32.max : size
            let uncompressedField = zip64 ? UInt32.max : uncompressedSize
            let timeAndDate: UInt32 = 0

            local.zipAppend(UInt32(0x0403_4b50))
            local.zipAppend(version)
            local.zipAppend(flags)
            local.zipAppend(entry.method)
            local.zipAppend(timeAndDate)
            local.zipAppend(entry.descriptor ? 0 : crc)
            local.zipAppend(entry.descriptor && !zip64 ? 0 : sizeField)
            local.zipAppend(entry.descriptor && !zip64 ? 0 : uncompressedField)
            local.zipAppend(UInt16(localName.count))
            local.zipAppend(UInt16(zip64 ? 20 : 0))
            local.append(localName)
            if zip64 { local.append(zip64Extra([UInt64(uncompressedSize), UInt64(size)])) }
            local.append(entry.data)
            if entry.descriptor {
                local.zipAppend(UInt32(0x0807_4b50))
                local.zipAppend(crc)
                if zip64 {
                    local.zipAppend(UInt64(size))
                    local.zipAppend(UInt64(uncompressedSize))
                } else {
                    local.zipAppend(size)
                    local.zipAppend(uncompressedSize)
                }
            }

            central.zipAppend(UInt32(0x0201_4b50))
            central.zipAppend(UInt16(0x0300) | version)
            central.zipAppend(version)
            central.zipAppend(flags)
            central.zipAppend(entry.method)
            central.zipAppend(timeAndDate)
            central.zipAppend(crc)
            central.zipAppend(sizeField)
            central.zipAppend(uncompressedField)
            central.zipAppend(UInt16(name.count))
            central.zipAppend(UInt16(zip64 ? 28 : 0))
            central.zipAppend(UInt16(0))
            central.zipAppend(UInt16(0))
            central.zipAppend(UInt16(0))
            central.zipAppend(UInt32(entry.unixMode) << 16)
            central.zipAppend(zip64 ? UInt32.max : offset)
            central.append(name)
            if zip64 { central.append(zip64Extra([UInt64(uncompressedSize), UInt64(size), UInt64(offset)])) }
        }

        let offset = UInt32(local.count)
        let size = UInt32(central.count)
        let count = UInt16(entries.count)
        local.append(central)
        if zip64 {
            let recordOffset = UInt64(local.count)
            local.zipAppend(UInt32(0x0606_4b50))
            local.zipAppend(UInt64(44))
            local.zipAppend(UInt16(45))
            local.zipAppend(UInt16(45))
            local.zipAppend(UInt32(0))
            local.zipAppend(UInt32(0))
            local.zipAppend(UInt64(count))
            local.zipAppend(UInt64(count))
            local.zipAppend(UInt64(size))
            local.zipAppend(UInt64(offset))
            local.zipAppend(UInt32(0x0706_4b50))
            local.zipAppend(UInt32(0))
            local.zipAppend(recordOffset)
            local.zipAppend(UInt32(1))
        }

        local.zipAppend(UInt32(0x0605_4b50))
        local.zipAppend(UInt16(0))
        local.zipAppend(UInt16(0))
        local.zipAppend(zip64 ? UInt16.max : count)
        local.zipAppend(zip64 ? UInt16.max : count)
        local.zipAppend(zip64 ? UInt32.max : size)
        local.zipAppend(zip64 ? UInt32.max : offset)
        local.zipAppend(UInt16(0))
        return local
    }

    private static func zip64Extra(_ fields: [UInt64]) -> Data {
        var bytes = Data()
        bytes.zipAppend(UInt16(1))
        bytes.zipAppend(UInt16(fields.count * 8))
        for field in fields { bytes.zipAppend(field) }
        return bytes
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc = UInt32.max
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = crc & 1 == 0 ? crc >> 1 : (crc >> 1) ^ 0xedb8_8320
            }
        }
        return ~crc
    }
}

extension Data {
    fileprivate mutating func zipAppend(_ value: some FixedWidthInteger) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
