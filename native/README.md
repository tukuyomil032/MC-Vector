# MC-Vector Native

The macOS edition of MC-Vector, written in SwiftUI. Servers, files, backups, Java, plugins and ngrok are handled by the Rust core it shares with the Tauri edition (`crates/mcvector-core`), reached through UniFFI (`crates/mcvector-ffi`).

To install the app, see the [main README](../README.md).

## Build it

You need macOS 15 or later, Xcode 26, and Rust from [rustup](https://rustup.rs/).

| Script | What it does |
| --- | --- |
| `native/run.sh` | Builds if needed, then opens the debug app with its logs in the terminal |
| `native/build.sh` | Builds the Rust core and the app |
| `native/test.sh` | Runs the Rust and Swift tests and the drift checks |

They work from any directory, and `--help` lists their options. Everything they make goes to `native/.build/`. Plain `swift build` and Xcode do not work, because the app links the Rust library that `build.sh` makes.

The debug app keeps its data apart from the released app, so your real servers are never touched.

## Read more

| About | Document |
| --- | --- |
| Folders and modules | [How the repository is laid out](../docs/development/structure.md) |
| Options, signing, generated code | [Building the Native app](../docs/development/native-build.md) |
| Everything else | [Documentation](../docs/README.md) |

## License

Everything under `native/` is licensed under the GNU General Public License v3.0 or later (see [LICENSE](LICENSE)), except the AI assistant and the GlassIntroKit copy described below. The shared Rust crates (`crates/`) and the Tauri edition stay under the MIT License in the repository root.

The AI assistant (`Sources/AIAssistantCore/` and `Sources/AIAssistantUI/`) is a modified version of **Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app**, licensed under the GNU Affero General Public License v3.0 with additional terms under section 7 (see `LICENSE`, `NOTICE.md` and `THIRD_PARTY_NOTICES.md` in each folder). It is not the original Droppy Code and is not made by, endorsed by, or affiliated with Droppy or Jordy Spruit. Because the native app links these parts, **the native app as distributed is conveyed under the terms of the AGPLv3**; the rest of `native/` stays GPLv3-or-later, which is compatible.

`Sources/GlassIntroKit/` is a modified copy of **[GlassIntroKit](https://github.com/Jiaxu-Li/GlassIntroKit) by Jiaxu Li**, licensed under the Apache License 2.0 (see `LICENSE` and `NOTICE` there), which may be combined with (A)GPLv3 code. Say so at the top of every file of the copy you change, as the ones changed so far do, and do not reformat it: `swift-format` and SwiftLint skip the folder.
