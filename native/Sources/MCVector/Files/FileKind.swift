// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// What only this app asks about a file name: which files its editor refuses
/// and which open in the NBT viewer.
enum FileKind {
    /// The extensions the editor refuses without reading (FILE-001, React's list).
    /// Other non-text files, such as .nbt or .dat, are refused when they turn out
    /// not to be UTF-8.
    static let binaryExtensions: Set<String> = [
        "jar", "zip", "png", "jpg", "jpeg", "gif", "ico", "exe", "dll", "class",
    ]

    static func isBinary(_ name: String) -> Bool {
        binaryExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Files holding one NBT compound (gzip, zlib or plain), shown as a tag tree.
    static let nbtExtensions: Set<String> = ["dat", "dat_old", "nbt", "schem", "schematic", "litematic"]

    static func isNbt(_ name: String) -> Bool {
        nbtExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// The simple icon style's symbol for Minecraft's data, a plain page; nil
    /// for the rest, which FilesKit knows.
    static func symbol(for name: String) -> String? {
        ["nbt", "dat", "mca"].contains((name as NSString).pathExtension.lowercased()) ? "doc" : nil
    }
}
