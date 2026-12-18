// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): provide host-owned English and Japanese strings to the assistant UI.

import Foundation

/// Lets the host app provide its localized string catalog without coupling this package to the app target.
@MainActor
public enum AssistantStrings {
    public static var lookup: (String, [String: String]) -> String? = { _, _ in nil }
    /// The host's UI language for numbers, durations and dates, which can differ from the Mac's
    /// ("Worked for 8秒" on an English UI with a Japanese Mac).
    public static var locale: () -> Locale = { .current }
}

/// Looks up an assistant UI string, falling back to English when the host has no translation.
@MainActor
func t(_ key: String, _ english: String, _ args: [String: String] = [:]) -> String {
    if let localized = AssistantStrings.lookup(key, args) {
        return localized
    }

    var result = english
    for (name, value) in args {
        result = result.replacingOccurrences(of: "{\(name)}", with: value)
    }
    return result
}

@MainActor
func assistantEffortTitle(_ title: String) -> String {
    switch title.lowercased() {
    case "default": t("native.assistant.shared.effort.default", "Default")
    case "minimal": t("native.assistant.shared.effort.minimal", "Minimal")
    case "low": t("native.assistant.shared.effort.low", "Low")
    case "medium": t("native.assistant.shared.effort.medium", "Medium")
    case "high": t("native.assistant.shared.effort.high", "High")
    case "extra high", "extra-high", "xhigh": t("native.assistant.shared.effort.extraHigh", "Extra High")
    case "max", "maximum": t("native.assistant.shared.effort.maximum", "Maximum")
    default: title
    }
}
