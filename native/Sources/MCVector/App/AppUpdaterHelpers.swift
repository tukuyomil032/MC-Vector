// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum UpdateChannel: String, CaseIterable, Identifiable, Sendable {
    case stable
    case beta

    var id: String { rawValue }

    var sparkleAllowedChannels: Set<String> {
        switch self {
        case .stable: []
        case .beta: [rawValue]
        }
    }

    init(storedValue: String?) {
        self = UpdateChannel(rawValue: storedValue ?? "") ?? .stable
    }
}

enum AppUpdaterHelpers {
    static func hasSigningKey(_ key: String?) -> Bool {
        guard let key else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func relativeLastCheck(
        date: Date?,
        now: Date,
        locale: Locale = .current
    ) -> String? {
        guard let date else { return nil }

        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
