// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// The prompt's text field. It takes the focus when it shows, and picks what is
/// selected each time it gets the focus: the system can focus it again after
/// the sheet is up, which selects everything.
struct PromptField: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let placeholder: String?
    /// What to select in the text; nil selects everything.
    let selection: ((String) -> NSRange)?
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field(string: text)
        field.selection = selection
        field.bezelStyle = .roundedBezel
        field.placeholderString = placeholder
        field.setAccessibilityLabel(label)
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Field: NSTextField {
        var selection: ((String) -> NSRange)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Once the sheet has set up its own first responder.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            applySelection()
            return true
        }

        override func selectText(_ sender: Any?) {
            super.selectText(sender)
            applySelection()
        }

        private func applySelection() {
            guard let selection else { return }
            currentEditor()?.selectedRange = selection(stringValue)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PromptField

        init(_ parent: PromptField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        /// Return and Escape, which the sheet's buttons would not get from the field.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline): parent.onSubmit()
            case #selector(NSResponder.cancelOperation): parent.onCancel()
            default: return false
            }
            return true
        }
    }
}
