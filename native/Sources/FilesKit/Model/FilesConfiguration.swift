// SPDX-License-Identifier: MIT

import AppKit

/// What an app tells the Files view about the folder it shows and itself.
@MainActor
public struct FilesConfiguration {
    /// Tells roots apart in saved settings (favorites, each folder's view).
    /// Keep it the same between launches.
    public var rootID: String
    /// The root's name, as the path bar shows it. A closure, so it can follow a rename.
    public var rootTitle: () -> String
    /// What messages call the root, e.g. "the project folder"; nil uses "the folder".
    public var rootName: (() -> String)?
    public var preferences: FilesPreferences
    /// The language to show, "en" or "ja". Read each time text is looked up, so
    /// reading observable state here makes views follow it.
    public var language: () -> String
    public var icons: FilesIconResolver
    /// Kinds the app adds to "group by kind". The first match wins, before the
    /// built-in kinds.
    public var extraKinds: [FilesKind]
    /// Called when the user opens a file. Nil opens it in its default app.
    public var onOpenFile: ((FilesOpenRequest) -> Void)?

    public init(
        rootID: String,
        rootTitle: @escaping () -> String,
        rootName: (() -> String)? = nil,
        preferences: FilesPreferences = FilesPreferences(),
        language: @escaping () -> String = { FilesConfiguration.systemLanguage },
        icons: FilesIconResolver = FilesIconResolver(),
        extraKinds: [FilesKind] = [],
        onOpenFile: ((FilesOpenRequest) -> Void)? = nil
    ) {
        self.rootID = rootID
        self.rootTitle = rootTitle
        self.rootName = rootName
        self.preferences = preferences
        self.language = language
        self.icons = icons
        self.extraKinds = extraKinds
        self.onOpenFile = onOpenFile
    }

    /// The languages FilesKit has text for.
    public nonisolated static let supportedLanguages = ["en", "ja"]

    /// The user's preferred language among `supportedLanguages`.
    public nonisolated static var systemLanguage: String {
        Bundle.preferredLocalizations(from: supportedLanguages).first ?? "en"
    }
}

/// A file the user opened.
public struct FilesOpenRequest: Hashable, Sendable {
    /// Relative to the root.
    public var path: String
    public var name: String
    public var size: UInt64
    /// The line to show, when the file was opened from a place that knows one.
    public var line: Int?

    public init(path: String, name: String, size: UInt64, line: Int? = nil) {
        self.path = path
        self.name = name
        self.size = size
        self.line = line
    }
}

/// A heading for "group by kind", and the files that go under it.
@MainActor
public struct FilesKind: Identifiable {
    public nonisolated let id: String
    public var title: () -> String
    public var matches: (FileEntry) -> Bool

    /// `id` must differ from the built-in kinds: folder, config, log, java,
    /// archive, image, script, text, code and other.
    public init(id: String, title: @escaping () -> String, matches: @escaping (FileEntry) -> Bool) {
        self.id = id
        self.title = title
        self.matches = matches
    }
}
