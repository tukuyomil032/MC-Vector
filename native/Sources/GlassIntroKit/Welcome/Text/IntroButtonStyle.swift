//===--- IntroButtonStyle.swift - GlassIntroKit -----------------------------===//
//
// This source file is part of the GlassIntroKit open source project
//
// Copyright (c) 2026 Jiaxu Li
// Licensed under the Apache License, Version 2.0
//
// See LICENSE for license information
//
// Modified by MC-Vector: bordered buttons stand in for the glass ones on macOS 15.
//
//===----------------------------------------------------------------------===//

import SwiftUI

extension View {
    /// The intro's buttons: Liquid Glass, or with Reduce Transparency on,
    /// opaque bordered buttons that stay legible over any picture.
    @ViewBuilder
    func introButtonStyle(prominent: Bool, reducesTransparency: Bool) -> some View {
        if #available(macOS 26, *), !reducesTransparency {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}
