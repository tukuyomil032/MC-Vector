// SPDX-License-Identifier: MIT

import Foundation

struct ArchiveZipReader {
    private let bytes: Data
    private let end: Int
    private(set) var offset: Int

    var remaining: Int { end - offset }

    init(_ bytes: Data) {
        self.init(bytes, start: bytes.startIndex, end: bytes.endIndex)
    }

    private init(_ bytes: Data, start: Int, end: Int) {
        self.bytes = bytes
        self.offset = start
        self.end = end
    }

    mutating func read<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        let start = offset - bytes.startIndex
        try skip(MemoryLayout<T>.size)
        return bytes.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: start, as: type)) }
    }

    mutating func skip(_ length: Int) throws {
        guard length >= 0, length <= remaining else {
            throw LocalFileSystemArchiveZip.invalid("The archive contains an out-of-range field.")
        }
        offset += length
    }

    mutating func data(_ length: Int) throws -> Data {
        let start = offset
        try skip(length)
        return bytes[start..<offset]
    }

    mutating func section(_ length: Int) throws -> Self {
        let start = offset
        try skip(length)
        return Self(bytes, start: start, end: offset)
    }
}
