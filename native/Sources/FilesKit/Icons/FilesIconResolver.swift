// SPDX-License-Identifier: MIT

import AppKit

/// Lets an app add its own colored icons or replace the built-in ones.
@MainActor
public struct FilesIconResolver {
    /// The icon's name for an entry, or nil to use the built-in choice.
    public var iconName: (_ name: String, _ isDirectory: Bool) -> String?
    /// The image for an icon name, or nil when the app has none by that name;
    /// FilesKit then looks among its own.
    public var image: (_ iconName: String) -> NSImage?

    public init(
        iconName: @escaping (_ name: String, _ isDirectory: Bool) -> String? = { _, _ in nil },
        image: @escaping (_ iconName: String) -> NSImage? = { _ in nil }
    ) {
        self.iconName = iconName
        self.image = image
    }
}
