// SPDX-License-Identifier: MIT

import Foundation

enum LocalFileSystemArchiveZip {
    enum Entry: Equatable {
        case directory
        case file(UInt64)
    }

    static func read(
        _ url: URL,
        limits: LocalFileSystemArchiveLimits,
        check: () throws -> Void
    ) throws -> [String: Entry] {
        try check()
        let data = try load(url, limits: limits, check: check)
        let end = try findEndRecord(data)
        let entries = try readCentralDirectory(data, end: end, limits: limits, check: check)
        return try validateEntries(entries, bytes: data, centralOffset: Int(end.start), limits: limits, check: check)
    }

    private static func load(
        _ url: URL, limits: LocalFileSystemArchiveLimits, check: () throws -> Void
    ) throws -> Data {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch {
            throw FilesError(.failed, detail: "Failed to inspect archive file: \(error)")
        }
        guard let sizeNumber = attributes[.size] as? NSNumber else {
            throw invalid("Archive file size is unavailable.")
        }
        let fileSize = sizeNumber.uint64Value
        guard fileSize >= 22 else { throw invalid("The archive is too short to be a ZIP file.") }
        guard fileSize <= limits.maxArchiveBytes, let expectedCount = Int(exactly: fileSize) else {
            throw tooLarge("The archive exceeds the compressed size limit.")
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: .alwaysMapped)
        } catch {
            throw FilesError(.failed, detail: "Failed to read archive file: \(error)")
        }
        try check()
        guard data.count == expectedCount else {
            throw invalid("The archive changed while it was read.")
        }
        return data
    }

    static func invalid(_ detail: String) -> FilesError {
        FilesError(.invalidArchive, detail: detail)
    }

    static func tooLarge(_ detail: String) -> FilesError {
        FilesError(.tooLarge, detail: detail)
    }
}
