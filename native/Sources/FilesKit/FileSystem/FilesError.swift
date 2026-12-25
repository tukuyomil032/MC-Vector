// SPDX-License-Identifier: MIT

import Foundation

/// Why a file operation failed.
public struct FilesError: Error, Hashable, Sendable {
    public enum Code: String, CaseIterable, Sendable {
        /// The name is taken.
        case alreadyExists
        /// The name is empty, too long, or has characters that are not allowed.
        case invalidName
        /// Too many files, too many bytes, or too deep.
        case tooLarge
        /// A source is not a plain file or folder, or changed while it was read.
        case invalidSource
        /// The archive is damaged, encrypted, or holds entries that are not allowed.
        case invalidArchive
        /// The path leaves the root or goes through a symbolic link.
        case unsafePath
        case notFound
        case timedOut
        case cancelled
        /// Anything else, such as a permission or disk error.
        case failed
    }

    public var code: Code
    /// Text for the user that replaces FilesKit's own, already in the app's language.
    public var message: String?
    /// An English note for logs. FilesKit never shows it.
    public var detail: String

    public init(_ code: Code, message: String? = nil, detail: String = "") {
        self.code = code
        self.message = message
        self.detail = detail
    }
}

extension FilesError: LocalizedError {
    public var errorDescription: String? { message ?? (detail.isEmpty ? code.rawValue : detail) }
}
