# MC-Vector Native

The macOS edition of MC-Vector, written in SwiftUI on top of a Rust core. What the app can do and how to install it is in the [main README](../README.md).

## Build it

You need macOS 15 or later, Xcode 26, and Rust from [rustup](https://rustup.rs/).

```sh
native/run.sh     # build and open the debug app
native/test.sh    # run the tests
native/build.sh   # build only
```

They work from any folder, and `--help` lists the options. Plain `swift build` and Xcode do not work, because the app links the Rust library. The debug app has its own data, so your real servers are never touched.

## Find your way

| Folder | Content |
|---|---|
| `Sources/MCVector/` | The app: windows, views and their models |
| `Sources/MCVectorCore/` | The typed Swift API of the Rust core in `crates/` |
| `Sources/MCVectorAssistant/`, `Sources/MCPKit/` | The AI assistant's tools for a server |
| `Sources/MCVectorEditorKit/` | Suggestions and checks of the file editor |
| `Resources/`, `scripts/`, `Tests/` | Texts and icons, captures and E2E, tests |

[STRUCTURE.md](../docs/STRUCTURE.md) explains how they fit together, [BUILD.md](../docs/BUILD.md) has signing and generated files, and [docs/](../docs/README.md) has one document for each feature.

## License

Everything under `native/` is licensed under the GNU General Public License v3.0 or later (see [LICENSE](LICENSE)), except the AI assistant and the GlassIntroKit copy described below. The shared Rust crates (`crates/`) and the Tauri edition stay under the MIT License in the repository root.

The AI assistant (`Sources/AIAssistantCore/` and `Sources/AIAssistantUI/`) is a modified version of **Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app**, licensed under the GNU Affero General Public License v3.0 with additional terms under section 7 (see `LICENSE`, `NOTICE.md` and `THIRD_PARTY_NOTICES.md` in each folder). It is not the original Droppy Code and is not made by, endorsed by, or affiliated with Droppy or Jordy Spruit. Because the native app links these parts, **the native app as distributed is conveyed under the terms of the AGPLv3**; the rest of `native/` stays GPLv3-or-later, which is compatible.

`Sources/GlassIntroKit/` is a modified copy of **[GlassIntroKit](https://github.com/Jiaxu-Li/GlassIntroKit) by Jiaxu Li**, licensed under the Apache License 2.0 (see `LICENSE` and `NOTICE` there), which may be combined with (A)GPLv3 code. Say so at the top of every file of the copy you change, as the ones changed so far do, and do not reformat it: `swift-format` and SwiftLint skip the folder.
