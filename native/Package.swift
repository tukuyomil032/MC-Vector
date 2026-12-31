// swift-tools-version: 6.2
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Build with native/build.sh, not `swift build` directly: the script builds the
// Rust core first and passes `-Xlinker -L native/.build/rust/lib` so the
// MCVectorFFI module can link libmcvector_ffi.a. All output stays in
// native/.build (REPO-002).

import PackageDescription

let package = Package(
    name: "MCVector",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "MCVector", targets: ["MCVector"]),
        .library(name: "MCVectorEditorKit", targets: ["MCVectorEditorKit"]),
        .library(name: "MCPKit", targets: ["MCPKit"]),
        .library(name: "AIAssistantCore", targets: ["AIAssistantCore"]),
        .library(name: "AIAssistantUI", targets: ["AIAssistantUI"]),
    ],
    // Approved packages only (requirements DEP-001, DEP-002, DEP-004). The Neon plugin pins
    // Neon by revision, so SwiftPM only accepts the plugin itself by revision too
    // (this is its 0.8.1 tag).
    dependencies: [
        .package(url: "https://github.com/krzyzanowskim/STTextView", from: "2.4.1"),
        .package(url: "https://github.com/krzyzanowskim/STTextView-Plugin-TextFormation", from: "0.7.0"),
        .package(url: "https://github.com/krzyzanowskim/STTextView-Plugin-Annotations", from: "1.3.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
        .package(
            url: "https://github.com/krzyzanowskim/STTextView-Plugin-Neon",
            revision: "5a30db4ce7908a5414e7b499e2379bdc49991cd1"
        ),
        // GlassKit and FilesKit are 0.x, so minor releases may break compatibility.
        .package(url: "https://github.com/tukuyomil032/GlassKit", .upToNextMinor(from: "0.2.4")),
        .package(url: "https://github.com/tukuyomil032/FilesKit", .upToNextMinor(from: "0.1.3")),
        // The light around the screen in the welcome tour. Its shader is compiled ahead of time.
        .package(url: "https://github.com/tornikegomareli/Aurora", exact: "0.5.2"),
    ],
    targets: [
        .target(
            name: "MCVectorEditorKit",
            path: "Sources/MCVectorEditorKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // A small localhost MCP server (Streamable HTTP over Network.framework) the AI assistant's
        // CLIs connect to. No third-party dependency.
        .target(
            name: "MCPKit",
            path: "Sources/MCPKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // The AI assistant's chat engine and UI: a modified version of Droppy Code, AGPL-3.0-only
        // with the section 7 terms in each folder's LICENSE (see NOTICE.md there). macOS 15+;
        // Apple Intelligence features will require macOS 26+.
        .target(
            name: "AIAssistantCore",
            path: "Sources/AIAssistantCore",
            exclude: ["LICENSE", "THIRD_PARTY_NOTICES.md", "NOTICE.md"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "AIAssistantUI",
            dependencies: ["AIAssistantCore"],
            path: "Sources/AIAssistantUI",
            exclude: ["LICENSE", "THIRD_PARTY_NOTICES.md", "NOTICE.md"],
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // The welcome tour's animation engine: a modified copy of GlassIntroKit (Apache-2.0, see
        // NOTICE there). The package itself needs macOS 26 and Swift 6.3; its glass is macOS 26+.
        .target(
            name: "GlassIntroKit",
            path: "Sources/GlassIntroKit",
            // scripts/build-shaders.sh makes the .metallib from the .metal.
            exclude: ["LICENSE", "NOTICE", "Shaders/WelcomeScene.metal", "Shaders/WelcomeScene.metal.sha256"],
            resources: [.process("Resources/Localizable.xcstrings"), .copy("Shaders/WelcomeScene.metallib")],
            swiftSettings: [.swiftLanguageMode(.v6), .defaultIsolation(MainActor.self)]
        ),
        // MC-Vector's side of the assistant: the server tools behind MCPKit, approval previews,
        // CLI sessions and conversation history.
        .target(
            name: "MCVectorAssistant",
            dependencies: ["MCVectorCore", "MCPKit", "AIAssistantCore"],
            path: "Sources/MCVectorAssistant",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // UniFFI-generated C header + hand-written module map for the Rust static library.
        .systemLibrary(
            name: "MCVectorFFI",
            path: "Sources/MCVectorFFI"
        ),
        // Typed Swift API over the Rust core. Generated/ holds the UniFFI Swift bindings.
        .target(
            name: "MCVectorCore",
            dependencies: ["MCVectorFFI"],
            path: "Sources/MCVectorCore",
            linkerSettings: [
                // System frameworks the Rust static library links against.
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedLibrary("iconv"),
            ]
        ),
        // Localized strings come from native/Resources/Localizable.xcstrings. build.sh compiles
        // it into the .app's Contents/Resources (en.lproj, ja.lproj), so the app uses Bundle.main.
        .executableTarget(
            name: "MCVector",
            dependencies: [
                "MCVectorCore",
                "MCVectorEditorKit",
                .product(name: "FilesKit", package: "FilesKit"),
                .product(name: "GlassKit", package: "GlassKit"),
                .product(name: "Aurora", package: "Aurora"),
                "AIAssistantUI",
                "GlassIntroKit",
                "MCVectorAssistant",
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "STTextView", package: "STTextView"),
                .product(name: "STTextView-Plugin-Neon", package: "STTextView-Plugin-Neon"),
                .product(name: "TextFormationPlugin", package: "STTextView-Plugin-TextFormation"),
                .product(name: "STTextViewAnnotationsPlugin", package: "STTextView-Plugin-Annotations"),
            ],
            path: "Sources/MCVector",
            // Sparkle.framework sits in Contents/Frameworks. The rpath is part of the target so
            // every link has it: `swift test` relinks this executable in the same build folder as
            // native/build.sh, and a later build does not relink just because its flags differ.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "MCVectorEditorKitTests",
            dependencies: ["MCVectorEditorKit"],
            path: "Tests/MCVectorEditorKitTests",
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "MCPKitTests",
            dependencies: ["MCPKit"],
            path: "Tests/MCPKitTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "AIAssistantCoreTests",
            dependencies: ["AIAssistantCore"],
            path: "Tests/AIAssistantCoreTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "AIAssistantUITests",
            dependencies: ["AIAssistantUI", "AIAssistantCore"],
            path: "Tests/AIAssistantUITests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "GlassIntroKitTests",
            dependencies: ["GlassIntroKit"],
            path: "Tests/GlassIntroKitTests",
            swiftSettings: [.swiftLanguageMode(.v6), .defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "MCVectorAssistantTests",
            dependencies: ["MCVectorAssistant", "MCVectorCore", "AIAssistantCore", "MCPKit"],
            path: "Tests/MCVectorAssistantTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "MCVectorTests",
            dependencies: ["MCVector", "MCVectorCore", .product(name: "FilesKit", package: "FilesKit")],
            path: "Tests/MCVectorTests"
        ),
        // Tests are laid out like Sources: Sources/<Target>/<path>/Foo.swift is
        // tested in Tests/<Target>Tests/<path>/FooTests.swift.
        .testTarget(
            name: "MCVectorCoreTests",
            dependencies: ["MCVectorCore"],
            path: "Tests/MCVectorCoreTests"
        ),
    ]
)
