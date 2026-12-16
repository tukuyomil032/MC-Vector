import AIAssistantCore
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Persists assistant conversations in a server-specific directory.
///
/// Conversations created before a server exists live under `assistant/unbound`.
/// Creating a server can move the active conversation to that server's directory.
public actor ConversationStore {
    private enum Location: Sendable {
        case unbound
        case server(String)

        var serverID: String? {
            switch self {
            case .unbound: nil
            case .server(let id): id
            }
        }

        /// A location for `serverID`; ids that could leave the assistant directory are refused.
        static func make(serverID: String?) throws -> Location {
            guard let serverID else { return .unbound }
            guard !serverID.isEmpty,
                serverID != ".",
                serverID != "..",
                !serverID.contains("/"),
                !serverID.contains("\\")
            else {
                throw ConversationStoreError.invalidServerID
            }
            return .server(serverID)
        }
    }

    private let assistantDirectory: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var locations: [UUID: Location] = [:]

    public init(rootDirectory: URL, fileManager: FileManager = .default) {
        self.assistantDirectory = rootDirectory.appendingPathComponent("assistant", isDirectory: true)
        self.fileManager = fileManager
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// The application-support root shared with the other MC-Vector editions.
    public static var defaultRootDirectory: URL {
        let appSupport =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        #if DEBUG
            let directoryName = "com.tukuyomi032.mcvector.debug"
        #else
            let directoryName = "com.tukuyomi032.mcvector"
        #endif
        return appSupport.appendingPathComponent(directoryName, isDirectory: true)
    }

    /// Lists valid conversation IDs in stable order. Missing directories are empty.
    public func list(serverID: String? = nil) throws -> [UUID] {
        let directory = try directoryURL(for: serverID)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )
        return urls.compactMap { url in
            guard url.pathExtension == "json" else { return nil }
            return UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        }.sorted { $0.uuidString < $1.uuidString }
    }

    /// Loads a conversation, returning nil when it does not exist.
    public func load(serverID: String? = nil, threadID: UUID) throws -> ThreadDocument? {
        let location = try Location.make(serverID: serverID)
        let document = try readDocument(threadID: threadID, at: location)
        locations[threadID] = location
        return document
    }

    private func readDocument(threadID: UUID, at location: Location) throws -> ThreadDocument? {
        let url = try documentURL(threadID: threadID, location: location)
        guard fileManager.fileExists(atPath: url.path) else { return nil }

        let data = try Data(contentsOf: url)
        let document = try decoder.decode(ThreadDocument.self, from: data)
        guard document.threadID == threadID else { throw ConversationStoreError.threadIDMismatch }
        return document
    }

    /// Loads a conversation from the location it is bound to (`unbound` when none).
    public func loadBound(threadID: UUID) throws -> ThreadDocument? {
        try load(serverID: locations[threadID]?.serverID, threadID: threadID)
    }

    /// Saves to the conversation's currently bound location, or to `unbound` by default.
    public func save(_ document: ThreadDocument) throws {
        let location = locations[document.threadID] ?? .unbound
        try write(document, at: location)
    }

    /// Saves to an explicit server location and updates the conversation's binding.
    public func save(_ document: ThreadDocument, serverID: String?) throws {
        let location = try Location.make(serverID: serverID)
        try write(document, at: location)
    }

    /// Deletes a conversation (its history and its settings) from one location.
    /// Returns false if no file existed.
    @discardableResult
    public func delete(serverID: String? = nil, threadID: UUID) throws -> Bool {
        let location = try Location.make(serverID: serverID)
        let urls = [
            try documentURL(threadID: threadID, location: location),
            try threadURL(threadID: threadID, location: location),
        ]
        var removed = false
        for url in urls where fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
            removed = true
        }
        if locations[threadID]?.serverID == serverID { locations.removeValue(forKey: threadID) }
        return removed
    }

    /// Deletes a live thread at its current binding, which may have moved during server creation.
    @discardableResult
    public func deleteBound(threadID: UUID, fallbackServerID: String?) throws -> (removed: Bool, serverID: String?) {
        let serverID = locations[threadID].map(\.serverID) ?? fallbackServerID
        return (try delete(serverID: serverID, threadID: threadID), serverID)
    }

    /// Moves one conversation, including a not-yet-saved conversation binding.
    /// An existing destination is kept intact and reported as an error.
    @discardableResult
    public func move(threadID: UUID, toServerID: String) throws -> Bool {
        let current = locations[threadID]?.serverID
        return try move(threadID: threadID, fromServerID: current, toServerID: toServerID)
    }

    /// Moves one conversation (history and settings) from a specific location. An existing
    /// destination is kept intact and reported as an error.
    @discardableResult
    public func move(threadID: UUID, fromServerID: String? = nil, toServerID: String) throws -> Bool {
        let source = try Location.make(serverID: fromServerID)
        let destination = try Location.make(serverID: toServerID)
        guard source.serverID != destination.serverID else {
            locations[threadID] = destination
            return false
        }

        let pairs = [
            (
                try documentURL(threadID: threadID, location: source),
                try documentURL(threadID: threadID, location: destination)
            ),
            (
                try threadURL(threadID: threadID, location: source),
                try threadURL(threadID: threadID, location: destination)
            ),
        ].filter { fileManager.fileExists(atPath: $0.0.path) }
        // Check every destination first, so a refused move changes nothing.
        guard !pairs.contains(where: { fileManager.fileExists(atPath: $0.1.path) }) else {
            throw ConversationStoreError.destinationAlreadyExists
        }
        for (from, to) in pairs {
            try fileManager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: from, to: to)
        }
        locations[threadID] = destination
        return !pairs.isEmpty
    }

    // MARK: Thread settings

    /// Saves a thread's own settings (provider, model, provider session id) to its bound location.
    public func saveThread(_ thread: ChatThread) throws {
        try writeThread(thread, at: locations[thread.id] ?? .unbound)
    }

    /// Saves a thread's settings to an explicit server location and updates the binding.
    public func saveThread(_ thread: ChatThread, serverID: String?) throws {
        try writeThread(thread, at: try Location.make(serverID: serverID))
    }

    /// Loads a thread's settings, nil when none were saved.
    public func loadThread(serverID: String? = nil, threadID: UUID) throws -> ChatThread? {
        let location = try Location.make(serverID: serverID)
        guard let thread = try readThread(threadID: threadID, at: location) else { return nil }
        locations[threadID] = location
        return thread
    }

    private func readThread(threadID: UUID, at location: Location) throws -> ChatThread? {
        let url = try threadURL(threadID: threadID, location: location)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let thread = try decoder.decode(ChatThread.self, from: Data(contentsOf: url))
        guard thread.id == threadID else { throw ConversationStoreError.threadIDMismatch }
        return thread
    }

    /// Every saved thread of a location, newest first. Unreadable files are skipped.
    public func listThreads(serverID: String? = nil) throws -> [ChatThread] {
        let directory = try directoryURL(for: serverID)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )
        return urls.compactMap { url -> ChatThread? in
            guard url.lastPathComponent.hasSuffix(Self.threadSuffix),
                let id = UUID(uuidString: String(url.lastPathComponent.dropLast(Self.threadSuffix.count))),
                let thread = try? decoder.decode(ChatThread.self, from: Data(contentsOf: url)),
                thread.id == id
            else { return nil }
            return thread
        }.sorted {
            if $0.updatedAt == $1.updatedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.updatedAt > $1.updatedAt
        }
    }

    /// Reads history without changing the locations used by live sessions.
    /// Search includes the untruncated text of every user and assistant message.
    public func threadSummaries(serverID: String? = nil, query: String = "") throws -> [AssistantThreadSummary] {
        let location = try Location.make(serverID: serverID)
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return try listThreads(serverID: serverID).compactMap { thread in
            let messages = historyMessages(threadID: thread.id, at: location)
            let summary = makeSummary(thread, messages: messages)
            guard
                AssistantThreadGrouping.matches(summary, query: query)
                    || messages.contains(where: {
                        $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    })
            else { return nil }
            return summary
        }
    }

    /// Reads a single history row without changing the binding used by its live session.
    public func threadSummary(serverID: String?, threadID: UUID) throws -> AssistantThreadSummary? {
        let location = try Location.make(serverID: serverID)
        guard let thread = try readThread(threadID: threadID, at: location) else { return nil }
        return makeSummary(thread, messages: historyMessages(threadID: threadID, at: location))
    }

    private func historyMessages(threadID: UUID, at location: Location) -> [String] {
        guard let document = try? readDocument(threadID: threadID, at: location) else { return [] }
        return document.items.compactMap { item in
            switch item.content {
            case .user(let message): message.text
            case .assistant(let message): message.text
            default: nil
            }
        }
    }

    private func makeSummary(_ thread: ChatThread, messages: [String]) -> AssistantThreadSummary {
        let preview =
            messages.reversed().lazy
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .first(where: { !$0.isEmpty }) ?? ""
        return AssistantThreadSummary(
            id: thread.id, title: thread.title,
            preview: String(preview.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: thread.updatedAt, provider: thread.provider, isPinned: thread.isPinned, activity: .idle)
    }

    @discardableResult
    public func rename(threadID: UUID, to title: String, serverID: String?) throws -> ChatThread? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, var thread = try loadThread(serverID: serverID, threadID: threadID) else {
            return nil
        }
        thread.title = title
        thread.hasCustomTitle = true
        try saveThread(thread, serverID: serverID)
        return thread
    }

    @discardableResult
    public func setPinned(_ pinned: Bool, threadID: UUID, serverID: String?) throws -> ChatThread? {
        guard var thread = try loadThread(serverID: serverID, threadID: threadID) else { return nil }
        thread.isPinned = pinned
        try saveThread(thread, serverID: serverID)
        return thread
    }

    /// A folder the assistant's CLI can use as its working directory for this location.
    public func workingDirectory(serverID: String?) throws -> URL {
        let directory = try directoryURL(for: serverID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static let threadSuffix = ".thread.json"

    private func writeThread(_ thread: ChatThread, at location: Location) throws {
        let url = try threadURL(threadID: thread.id, location: location)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(thread).write(to: url, options: .atomic)
        locations[thread.id] = location
    }

    private func threadURL(threadID: UUID, location: Location) throws -> URL {
        try directoryURL(for: location.serverID)
            .appendingPathComponent(threadID.uuidString.lowercased() + Self.threadSuffix, isDirectory: false)
    }

    /// Binds an in-memory conversation to a location before it has a saved document.
    public func bind(threadID: UUID, serverID: String?) throws {
        locations[threadID] = try Location.make(serverID: serverID)
    }

    private func write(_ document: ThreadDocument, at location: Location) throws {
        let url = try documentURL(threadID: document.threadID, location: location)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(document)
        try data.write(to: url, options: .atomic)
        locations[document.threadID] = location
    }

    private func documentURL(threadID: UUID, location: Location) throws -> URL {
        try directoryURL(for: location.serverID)
            .appendingPathComponent(threadID.uuidString.lowercased() + ".json", isDirectory: false)
    }

    private func directoryURL(for serverID: String?) throws -> URL {
        let location = try Location.make(serverID: serverID)
        switch location {
        case .unbound:
            return assistantDirectory.appendingPathComponent("unbound", isDirectory: true)
        case .server(let id):
            return assistantDirectory.appendingPathComponent(id, isDirectory: true)
        }
    }
}

public enum ConversationStoreError: Error, Equatable {
    case invalidServerID
    case threadIDMismatch
    case destinationAlreadyExists
}
