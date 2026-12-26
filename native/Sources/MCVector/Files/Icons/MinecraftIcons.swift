// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import FilesKit

/// The icons of Minecraft's own folders and files, in Contents/Resources/MaterialIcons.
/// Material has none for the folders; those are drawn in its format by
/// native/scripts/build-folder-icons.ts.
enum MinecraftIcons {
    static let folders = aliases([
        "mcv-folder-world": ["world"],
        "mcv-folder-world-nether": ["world_nether", "dim-1"],
        "mcv-folder-world-end": ["world_the_end", "dim1"],
        "mcv-folder-versions": ["versions"],
        "mcv-folder-datapacks": ["datapacks"],
        "mcv-folder-resourcepacks": ["resourcepacks", "texturepacks"],
        "mcv-folder-crash-reports": ["crash-reports"],
        "mcv-folder-schematics": ["schematics", "schematic", "structures"],
        "mcv-folder-paper": [".paper", ".paper-remapped", "paper"],
        "mcv-folder-bukkit": ["bukkit"],
    ])

    static let extensions = aliases([
        "minecraft": [
            "dat", "dat_old", "nbt", "mca", "mcr", "mcfunction", "mcmeta", "schem", "schematic", "litematic",
        ]
    ])

    @MainActor
    static let resolver = FilesIconResolver(
        iconName: { name, isDirectory in
            let lowered = name.lowercased()
            if isDirectory { return folders[lowered] }
            return extensions[(lowered as NSString).pathExtension]
        },
        image: { image(named: $0) },
        symbol: FileKind.symbol(for:)
    )

    /// "Group by kind" puts these under their own heading, with lock files (session.lock).
    @MainActor
    static let kind = FilesKind(
        id: "minecraft", title: { L10n.t("native.files.group.minecraft") },
        matches: { entry in
            guard !entry.isDirectory else { return false }
            let ext = (entry.name as NSString).pathExtension.lowercased()
            return ext == "lock" || extensions[ext] != nil
        })

    @MainActor private static var imageCache: [String: NSImage] = [:]
    @MainActor private static var missingImages: Set<String> = []

    @MainActor
    private static func image(named name: String) -> NSImage? {
        if let cached = imageCache[name] { return cached }
        if missingImages.contains(name) { return nil }
        guard
            let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "MaterialIcons"),
            let image = NSImage(contentsOf: url)
        else {
            missingImages.insert(name)
            return nil
        }
        imageCache[name] = image
        return image
    }

    private static func aliases(_ icons: [String: [String]]) -> [String: String] {
        var map: [String: String] = [:]
        for (icon, names) in icons {
            for name in names { map[name] = icon }
        }
        return map
    }
}
