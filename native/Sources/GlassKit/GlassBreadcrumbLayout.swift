// SPDX-License-Identifier: GPL-3.0-or-later

/// The relationship between the breadcrumb paths before and after an update.
public enum GlassBreadcrumbDirection: Equatable, Sendable {
    case deeper
    case shallower
    case sideways
    case none
}

/// The indices and direction affected by changing a breadcrumb path.
struct GlassBreadcrumbChange: Equatable {
    let kept: Int
    let entering: [Int]
    let leaving: [Int]
    let direction: GlassBreadcrumbDirection

    init(from previous: [String], to next: [String]) {
        let sharedCount = zip(previous, next).prefix { $0.0 == $0.1 }.count
        kept = sharedCount
        entering = Array(sharedCount..<next.count)
        leaving = Array(sharedCount..<previous.count)

        if previous == next {
            direction = .none
        } else if sharedCount == previous.count {
            direction = .deeper
        } else if sharedCount == next.count {
            direction = .shallower
        } else {
            direction = .sideways
        }
    }

    /// Returns the stable identity for the crumb at zero-based `depth`,
    /// including every component from the root through that crumb.
    /// Each component is prefixed by its UTF-8 byte length, so a slash inside a
    /// component cannot make a multi-component prefix collide with it.
    /// Depth is clamped to the available crumbs; a negative depth identifies
    /// the root crumb. An empty path has a root identity of its own.
    static func crumbID(depth: Int, in components: [String]) -> String {
        guard !components.isEmpty else { return "crumb:" }
        let boundedDepth = min(max(depth, 0), components.count - 1)
        let prefix = components.prefix(boundedDepth + 1)
            .map { "\($0.utf8.count):\($0)" }
            .joined()
        return "crumb:\(prefix)"
    }

    /// Delay for an entering crumb at `index` in an entering wave.
    /// The first crumb starts immediately. Invalid indices or an empty wave
    /// return zero; leaving crumbs do not receive a stagger.
    static func stagger(index: Int, among count: Int) -> Double {
        guard count > 0, index >= 0, index < count else { return 0 }
        return Double(index) * GlassTuning.landingWaveStep
    }
}
