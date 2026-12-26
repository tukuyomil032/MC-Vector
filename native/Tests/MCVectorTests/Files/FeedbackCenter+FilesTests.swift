// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Testing

@testable import MCVector

@Suite("FeedbackCenter as FilesFeedback")
@MainActor
struct FeedbackCenterFilesTests {
    @Test func toastsKeepTheirKindAndTitle() {
        let kinds: [(FilesToast.Kind, FeedbackCenter.ToastKind)] = [
            (.success, .success), (.info, .info), (.warning, .warning), (.error, .error),
        ]
        for (kind, expected) in kinds {
            let center = FeedbackCenter()
            (center as any FilesFeedback).show(FilesToast(kind, "Saved"))
            #expect(center.toast?.kind == expected)
            #expect(center.toast?.title == "Saved")
        }
    }
}
