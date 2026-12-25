// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveZipReaderTests {
    @Test
    func readsLittleEndianValuesFromASlice() throws {
        let bytes = Data([0, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12, 0])
        var reader = ArchiveZipReader(bytes.dropFirst().dropLast())
        let short = try reader.read(UInt16.self)
        let long = try reader.read(UInt32.self)
        #expect(short == 0x1234)
        #expect(long == 0x1234_5678)
        #expect(reader.remaining == 0)
    }

    @Test
    func boundsReadToSectionAndPreservesOffsetOnFailure() throws {
        var reader = ArchiveZipReader(Data([1, 2, 3]))
        var field = try reader.section(1)
        #expect(throws: FilesError.self) { try field.read(UInt16.self) }
        #expect(throws: FilesError.self) { try field.skip(Int.max) }
        #expect(throws: FilesError.self) { try field.skip(-1) }
        #expect(field.offset == 0)
        let value = try field.read(UInt8.self)
        #expect(value == 1)
        #expect(reader.remaining == 2)
    }
}
