// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// A setting of the tour under its name.
struct TourSetting<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 7) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.62)).fixedSize()
            content()
        }
    }
}

/// A switch with its name above it.
struct TourSwitch: View {
    let title: String
    let isOn: Binding<Bool>

    var body: some View {
        TourSetting(title: title) {
            Toggle(title, isOn: isOn.animation(Motion.snappy))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.large)
                .padding(.top, 8)
        }
    }
}

/// A few choices side by side in a capsule; a lighter one slides under the picked choice.
struct TourChoice<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(Motion.snappy) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.66))
                        .padding(.horizontal, 18)
                        .frame(height: 34)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(.white.opacity(0.2))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glassSurface(Capsule())
        .padding(.top, 4)
    }
}
