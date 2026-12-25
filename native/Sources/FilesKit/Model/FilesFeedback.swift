// SPDX-License-Identifier: MIT

/// How the Files view talks to the user. Implement it to show messages in the
/// app's own style.
@MainActor
public protocol FilesFeedback: AnyObject {
    /// A short message that goes away by itself.
    func show(_ toast: FilesToast)

    /// Returns true when the user agrees, false when they cancel.
    func ask(_ confirmation: FilesConfirmation) async -> Bool

    /// Returns the text without surrounding spaces, or nil when the user cancels.
    func ask(_ prompt: FilesPrompt) async -> String?

    /// A failure the user should read. Does not wait for them.
    func showError(_ title: String, message: String?)
}

public struct FilesToast: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case success, info, warning, error
    }

    public var kind: Kind
    public var title: String

    public init(_ kind: Kind, _ title: String) {
        self.kind = kind
        self.title = title
    }
}

public struct FilesConfirmation: Hashable, Sendable {
    public var title: String
    public var description: String?
    public var confirmLabel: String
    /// The action destroys something, so Cancel should be the default button.
    public var isDanger: Bool

    public init(title: String, description: String? = nil, confirmLabel: String, isDanger: Bool = false) {
        self.title = title
        self.description = description
        self.confirmLabel = confirmLabel
        self.isDanger = isDanger
    }
}

public struct FilesPrompt: Hashable, Sendable {
    public var title: String
    /// What the text field is for.
    public var label: String
    public var defaultValue: String
    public var placeholder: String?
    public var confirmLabel: String
    /// Select the name without its extension when the prompt opens.
    public var selectsBaseName: Bool

    public init(
        title: String, label: String, defaultValue: String = "", placeholder: String? = nil,
        confirmLabel: String, selectsBaseName: Bool = false
    ) {
        self.title = title
        self.label = label
        self.defaultValue = defaultValue
        self.placeholder = placeholder
        self.confirmLabel = confirmLabel
        self.selectsBaseName = selectsBaseName
    }
}
