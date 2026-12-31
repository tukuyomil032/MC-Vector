# MC-Vector Native (SwiftUI)

The macOS-only Native edition of MC-Vector. The UI is written entirely in SwiftUI; all server, file, backup, Java, plugin and Ngrok logic comes from the same Rust core as the Tauri edition (`crates/mcvector-core`), exposed to Swift through UniFFI (`crates/mcvector-ffi`).

The Native edition is implemented as a separate SwiftUI product and is prepared for independent releases alongside the Tauri edition.

## Relationship with the Tauri edition

- Both editions read and write the **same data** (`~/Library/Application Support/com.tukuyomi032.mcvector`).
- Only **one edition can run at a time**. The second one shows a dialog (bring the running one to the front, or quit) and exits without touching any data.
- Debug builds of both editions use `com.tukuyomi032.mcvector.debug` instead, so development never touches your real servers.

## Requirements

- macOS 15 or later
- Xcode 26 or the matching Command Line Tools (Swift 6)
- Rust (stable) via rustup
- For universal (Intel + Apple silicon) builds: `rustup target add x86_64-apple-darwin aarch64-apple-darwin`

## Scripts

All three scripts work from any directory.

| Script | What it does | Options |
|---|---|---|
| `native/build.sh` | Builds the Rust core, regenerates the Swift bindings, builds the Swift app and assembles `MC-Vector Native.app` (signed as described in [Signing debug builds](#signing-debug-builds)) | `--release`, `--universal`, `--clean`, `--verbose` |
| `native/run.sh` | Builds if needed, then launches the app in the foreground with its logs in the terminal | `--release`, `--no-build` |
| `native/test.sh` | Runs the Rust core tests, the Swift tests, the bindings drift check and the strings drift check, then prints a summary | `--rust-only`, `--swift-only`, `--check-bindings`, `--check-strings`, `--filter <pattern>` |

Logs use symbols and colors; set `NO_COLOR=1` (or pipe the output) for plain text.

## Where build output goes

Everything — Cargo output, SwiftPM build and cache, temp files, the `.app` — goes to `native/.build/`. Nothing is written to `~/Library/Developer/Xcode/DerivedData`, `~/Library/Caches`, or `/tmp`. The scripts refuse to write outside `native/.build`. Delete that folder (or run `native/build.sh --clean`) to start from scratch.

Do not build with plain `swift build` or Xcode: the Swift package links the Rust static library that `build.sh` produces.

## Working on GlassKit

The glass controls come from the [GlassKit](https://github.com/tukuyomil032/GlassKit) package; its [docs](https://github.com/tukuyomil032/GlassKit/tree/main/docs) have the guides and the API reference. To try changes to it in this app before they are released, point the build at your own checkout (run from the repository root):

```sh
swift package --package-path native --scratch-path native/.build/swift edit GlassKit --path /path/to/GlassKit
native/build.sh
```

`build.sh` now compiles that checkout. Both path options are needed: without them SwiftPM does not change the build that `build.sh` runs. While editing, `native/Packages/GlassKit` is a link to your checkout; git ignores it.

Go back to the released version with:

```sh
swift package --package-path native --scratch-path native/.build/swift unedit GlassKit
```

## FilesKit and the Files view

The Files view is [FilesKit](https://github.com/tukuyomil032/FilesKit), a package of its own (MIT): the views, toolbar, file operations, undo, general icons and their English and Japanese texts. It knows nothing about servers. This app adds the rest in `Sources/MCVector/Files/`:

FilesKit's [docs](https://github.com/tukuyomil032/FilesKit/tree/main/docs) have the guides and the API reference. FilesKit does not watch the folder: code outside the Files view that changes a server's files calls `AppState.filesChanged(_:)`, and the open list is read again. The assistant's tools do this.

- `MCVectorFileSystem` reads and changes files through the Rust core, and `FilesHost` holds one server's model, open file and Check Format.
- `FilesView` shows `FilesBrowser`, the editor or the NBT viewer, and gives the browser Minecraft's facts, Check Format and the server's actions.
- `MinecraftIcons` adds Minecraft's icons and file kinds.
- `MCVectorFileSystemTests` runs the same steps on the core and on FilesKit's `LocalFileSystem` and compares the results. When you change file handling in one, change the other.

To work on both at once, use a local checkout of FilesKit:

```sh
swift package --package-path native --scratch-path native/.build/swift edit FilesKit --path <path to FilesKit>
swift package --package-path native --scratch-path native/.build/swift unedit FilesKit
```

## Updates (Sparkle)

The Native app uses Sparkle 2.10.1 and the appcast at
`https://tukuyomil032.github.io/MC-Vector/appcast.xml`. Generate an EdDSA key pair
with Sparkle's `generate_keys` tool. Put only the public key in
`native/Resources/sparkle-public-key.txt`, or pass it as
`SPARKLE_PUBLIC_ED_KEY` while building. Keep the private key out of the repository
and store it as the GitHub Actions secret `SPARKLE_ED_PRIVATE_KEY` for appcast
publication with Sparkle's `sign_update` tool. The checked-in public-key file is
an empty placeholder, so builds without a configured key cannot verify updates.
`native/version.env` is the canonical Native product version. `MCVECTOR_APP_VERSION`
can override it for a specific build; the build number remains the numeric git
revision count for Sparkle's update ordering.

Run `just release` from `main`, choose Swift, and enter a version newer than both
the latest Native stable and beta releases. The command opens the same release
preparation PR flow as Tauri. After that PR merges, `.github/workflows/release.yml`
publishes a separate `native-vVERSION` GitHub Release, builds and signs the
universal ZIP, and appends its Markdown notes to `appcast.xml` on `gh-pages`.
Prereleases receive the `beta` Sparkle channel; stable items omit it. Stable
Native releases also create or update the `mc-vector-native` Homebrew Cask.

`native/CHANGELOG.md` is the Native release-notes source. Its manually written
`Unreleased` notes become the `0.0.1` entry during the first release preparation;
later entries are generated from changes under `native/`, `crates/mcvector-core/`,
and `crates/mcvector-ffi/`.
The appcast embeds each release's Markdown notes for Sparkle's standard updater.

`SUEnableAutomaticChecks` defaults to `false` for debug builds and `true` for
`--release` builds. Set `SPARKLE_ENABLE_AUTOMATIC_CHECKS=true` or `false` to
override that default. Sparkle follows its normal update schedule, and its own
preferences store the user's later choice. Manual checks remain available when
automatic checks are off; automatic downloading and installation stay disabled.

## Debug symbols of releases

`--release` builds strip the executable before signing and keep its symbols in `native/.build/dsym/MCVector.dSYM`. The release workflow stores that folder as the artifact `native-dsym-VERSION` for 90 days; it is not part of the published files. To read an address from a crash report:

```sh
atos -o MCVector.dSYM/Contents/Resources/DWARF/MCVector -arch arm64 -l <load address> <address>
```

## Signing debug builds

macOS remembers privacy grants (Accessibility, Documents, …) by the app's code signature. An ad-hoc signature changes with every build, so each build looks like a new app and loses its grants. `build.sh` therefore signs with, in order:

1. `MCVECTOR_SIGN_IDENTITY` when set (`-` forces an ad-hoc signature);
2. ad-hoc for `--release` builds, since the local certificate means nothing on other Macs;
3. a code-signing certificate named `MC-Vector Dev` when the keychain has one;
4. otherwise ad-hoc, with a warning (CI takes this path).

Create the certificate once per machine (free, about a minute): Keychain Access › Keychain Access menu › Certificate Assistant › Create a Certificate… — name `MC-Vector Dev`, identity type *Self-Signed Root*, certificate type *Code Signing*, tick *Let me override defaults* and set the validity to 3650 days; keep the other defaults and store it in the login keychain. `security find-identity -p codesigning` should list it (marked not trusted, which is fine for local signing). On the first signed build, allow `codesign` to use the key with *Always Allow*.

## Generated bindings

`native/Sources/MCVectorCore/Generated/` (Swift) and `native/Sources/MCVectorFFI/MCVectorFFI.h` (C header) are generated by UniFFI and **committed**, so API changes in the Rust core show up in pull requests. `native/Sources/MCVectorFFI/module.modulemap` is hand-written.

When you change the public API in `crates/mcvector-ffi`, run `native/build.sh` and commit the regenerated files together with the Rust change. `native/test.sh --check-bindings` (also run in CI) fails if they are out of date.

## Strings

The texts come from two sources, and `native/Resources/Localizable.xcstrings` (a String Catalog) holds both:

- The React dictionaries `src/i18n/locales/en.ts` and `ja.ts`. They are the source of truth for every text the Native edition shares with the React UI.
- `native/Resources/native-strings.json`, for texts only the Native edition uses. Each key has `en` and `ja` values, and its keys must not exist in the React dictionaries.

After changing either source, regenerate the catalog and commit it:

```sh
bun native/scripts/sync-strings.ts
```

The output is deterministic. `native/test.sh --check-strings` fails while the committed catalog is out of date. `build.sh` compiles the catalog with `xcstringstool` into `en.lproj` and `ja.lproj` inside the app bundle.

In Swift, look texts up with `L10n.t("react.key", ["name": value])`. React's `{name}` placeholders are kept and filled by name. The language follows `locale` in the shared `config.json`, otherwise the system language.

## UI approach

The [General Settings API](GENERAL_SETTINGS.md) documents shared defaults,
validation, restart behavior, and synchronization with `server.properties`.

The Native edition keeps the Tauri edition's screens and features, but it is a Mac app: it follows Apple's Human Interface Guidelines and uses the standard SwiftUI and macOS components (sidebar list, system sidebar toggle, toolbar items, toolbar search, `Form`, `Table`, sheets, alerts, context menus, `ContentUnavailableView`). Do not recreate web widgets or the web color theme.

## Screenshots of the app

`native/scripts/capture.sh` launches the debug app in a known state and saves a screenshot of its window, for reviews and for checking features against the React UI reference:

```sh
native/scripts/capture.sh --fixture groups --locale ja SHELL-ROOT TOAST-stack-3
```

- States are defined in `Sources/MCVector/Capture/CaptureState.swift` (debug builds only).
- `--fixture` picks the server data in `scripts/fixtures/<name>/` (`e2e`, `groups`, or `empty`); each launch gets a fresh copy in `~/Library/Caches/com.tukuyomi032.mcvector.capture/fixtures/`, so your real data is never touched.
- Output: `native/.build/captures/<locale>/<ID>.png`. The terminal needs the Screen Recording permission.
- States that open a context menu (`*-context-menu`) post a right click, which needs the Accessibility permission for "MC-Vector Native". Without it the capture stops at once and opens that settings pane. The grant survives rebuilds only with a stable signature (see [Signing debug builds](#signing-debug-builds)).

## Videos of the welcome tour

The loops in `native/Resources/Tour/` show the real app, once per language. After a change to a screen they show, record them again:

```sh
native/scripts/tour-videos.sh                      # all scenes, English and Japanese
native/scripts/tour-videos.sh --locale ja plugins  # one of them
```

- The scenes are scripts in `Sources/MCVector/Capture/Film/` (debug builds only). They run on fixture data, with a drawn pointer; `scripts/lib/tour-record.swift` records only the app's own windows.
- It needs `ffmpeg` and the Screen Recording permission. The `server` scene also needs `jq`, Java 21 and the network, because it starts a real Paper server.
- Watch the result before committing it: the texts, the seam of the loop, and that no name or path of your Mac is visible.

## What's new

After an update to a stable version (one without `-beta`), a window introduces its new features once. Someone who just installed the app sees the welcome tour instead, and when an update brings the tour too, the new features wait for the next launch.

`Resources/whats-new.json` holds the words in both languages. The recordings are not in the app: they are downloaded before the window opens and deleted when it closes. `scripts/whats-new-media.mjs` looks after them.

Before a stable release:

1. Add the version with its features to `whats-new.json`, without `video`. List the most important first:

   ```json
   {
     "releases": [
       {
         "version": "1.0.0",
         "features": [
           {
             "id": "files",
             "en": { "title": "A new file browser", "text": "Four views and Quick Look." },
             "ja": { "title": "新しいファイル画面", "text": "4つの表示とクイックルック。" }
           }
         ]
       }
     ]
   }
   ```

2. Record `<id>-en.mp4` and `<id>-ja.mp4` for each, 1520 × 940, close to what they show: `native/scripts/tour-videos.sh --locale ja --whats-new 1.0.0`, then the same with `en`. The scenes are `NEWFILM-…` in `Capture/Film/`. The window covers the two upper corners with its buttons and fades the lowest part.
3. Run `node native/scripts/whats-new-media.mjs write 1.0.0 <folder>`. It adds the address, size and SHA-256 of each recording.
4. Publish the files on GitHub as the prerelease `native-whats-new-1.0.0` (a prerelease never becomes "Latest"). The app takes only files that match the JSON, so do not replace them later.
5. Merge the JSON, then prepare the release as usual. **Prepare Release PR** runs `whats-new-media.mjs check` and stops when a feature, a language or a recording is missing.

`WhatsNewRules` decides, `WhatsNewMedia` downloads, and `WhatsNewCoordinator` brings them together. `VERIFY-whats-new` goes through several launches with a server on this Mac. Develop › UI Playground shows the window with sample features.

## Light and taps of the welcome tour

A light runs around the whole screen during the tour. It starts gray, gains color with every page and ends in Apple Intelligence's colors.

- `Sources/MCVector/Onboarding/Glow/`: [Aurora](https://github.com/tornikegomareli/Aurora) draws it. `TourGlowPalette` mixes the colors, `TourGlowMotion` works out the shape for any moment, and `TourReactions` passes on what happens in the tour. The app uses the style `breath`; Develop › UI Playground compares it with nine others.
- `Sources/MCVector/Onboarding/Haptics/`: `TourHapticScore` says which taps belong to which moment. macOS plays them only while a finger is on the trackpad. Automated runs write them to the log as `[haptic]` lines instead.
- With Reduce Motion the light only changes its colors, and the run of taps before the last page's icon is left out.

## Setup guide

The guide in `Sources/MCVector/Onboarding/Guide/` leads from an empty server list to a running server by lighting the real controls.

- `SetupGuide` decides the step from what the app shows, never from what was clicked. A new step needs its facts there, its texts (`onboarding.guide.<name>.title` and `.text`) and, when it lights a control, a `GuideAnchor` behind that control.
- `SetupGuideRunner` reads the app and `SpotlightWindow` draws the dark part and the card in a window of its own. Clicks reach the real control through the clear hole.
- `VERIFY-guide` clicks through all of it on fixture data; `VERIFY-real-guide` does so with a real Paper server.

## E2E

Run `native/scripts/e2e.sh --locale ja` to build and run the Native pass/fail suite.
Use `--no-build` after an existing debug build, or pass state IDs to run a subset:

```sh
native/scripts/e2e.sh --locale ja --no-build VERIFY-files VERIFY-editor
native/scripts/e2e.sh --locale en --all
```

The default suite runs `E2E-relaunch`, `E2E-navigate`, and every `VERIFY-*`
state except `VERIFY-real-*`. `--all` includes the real Paper states, which
require network access and a compatible Java installation. `--offline` skips
every state that reaches the internet (`NETWORK_IDS` in `e2e.sh`: the server
jar downloads of `VERIFY-create-paper`, `-vanilla` and `-cancel`, the plugin
search of `VERIFY-clicks-plugins`, and `VERIFY-real-*`) and lists them as `SKIP`. Relaunch checks
window restoration across two direct executable launches and graceful quits;
navigation checks routes and Settings; verification states emit explicit
success/failure checks for server, file, and editor operations. `VERIFY-clicks`
presses the glass buttons with mouse events sent to the app's own window; the
other states call the actions directly. None of them posts system mouse events,
so they need no Accessibility grant (only some capture states do). The app
stays behind the one you are using (`MCVECTOR_BACKGROUND=1`, see
`BackgroundRun.swift`), so you can keep working while the suite runs.
Both `e2e.sh` and `capture.sh` start a copy of the app marked `LSUIElement`
(`native/.build/app-background`), which macOS never puts in front.

## CI

- `.github/workflows/ci-native.yml` (every push touching `native/`, the
  shared crates, or the strings and version sources): Lint & Format
  (Xcode's `swift-format`, SwiftLint 0.65.1, `cargo fmt`), then
  `native/build.sh` and `native/test.sh`.
- `.github/workflows/ci-e2e-native.yml` (pull requests, `main`, or by hand):
  `native/scripts/e2e.sh --offline`.

Both run on `macos-26` with Xcode 26.3, the same as local builds. Builds are
signed ad-hoc there (see [Signing debug builds](#signing-debug-builds)).
`build.sh` and `test.sh` run with `VERBOSE=1`, so every tool's output is in the
job log. A failed E2E state prints the last 40 lines of its app log (locally
too); the full logs of every state are uploaded as the `native-e2e-logs`
artifact.

Each state gets fresh fixture data. The runner requires readiness, a living
process for two seconds after readiness, and at least one successful check.
Any failed check, unknown state, readiness timeout (30 seconds, or 300 seconds
for real Paper), or early exit fails the state. A table reports each result,
elapsed seconds, and the first failure. Exit status is 1 when any state fails,
or 2 for invalid usage or when another non-capture MCVector process is running.
The runner refuses to proceed if it cannot inspect the process list.

Logs and fixture data use the same runtime directory as capture:
`~/Library/Caches/com.tukuyomi032.mcvector.capture`, overridable with
`MCVECTOR_CAPTURE_RUN_DIR=<absolute path>`. Build output stays in `native/.build`.
The runner stops its app and fixture servers after each state. Quit any normal
MCVector session before running it.

## Layout

```
native/
├─ Package.swift
├─ build.sh  run.sh  test.sh
├─ scripts/
│  ├─ lib/            shared shell helpers (logging, bindings)
│  ├─ build-shaders.sh compiles GlassIntroKit's Metal scene (run after changing the .metal file)
│  ├─ sync-strings.ts generates Resources/Localizable.xcstrings
│  └─ sync-versions.ts generates Resources/minecraft-versions.json
├─ Resources/         Info.plist template, Localizable.xcstrings, native-strings.json
├─ Sources/
│  ├─ MCVector/       SwiftUI app
│  ├─ GlassIntroKit/  modified copy of GlassIntroKit, for the welcome tour (Apache-2.0)
│  ├─ MCVectorCore/   typed Swift API over the Rust core (+ Generated/)
│  └─ MCVectorFFI/    C header and module map for the Rust library
└─ Tests/             one test target per module, laid out like Sources/
```

## Tests

Tests mirror `Sources/` by path and name: `Sources/<Module>/<path>/Foo.swift` is tested in `Tests/<Module>Tests/<path>/FooTests.swift` (`Foo+Bar.swift` → `Foo+BarTests.swift`), one suite per file named after the type. Helpers live in `Tests/<Module>Tests/Support/`.

- Every change ships its tests in the same commit. `TestLayoutTests` fails when a source file has no mirrored test file and no line in `Tests/untested-sources.txt`, which lists the few pure-drawing views with the reason they have none (and fails again when a listed file gains tests or is gone).
- Decisions inside a SwiftUI view (enabling, which item shows, sizes, text) live in a static function or a `…Rules` enum next to the view, so they are tested without a view tree. What the window looks like and how it reacts to real clicks is covered by `native/scripts/e2e.sh` and the capture runner, not by unit tests.
- Code that calls the Rust core is tested against the real core: `Support/TestCore.swift` starts it once per test process on `native/.build/test-data/run-<pid>` with fixture servers. Tests that change files work in their own `TestCore.workspace(_:)`; tests that add servers use `ServerClone` and clean up. Suites that share app-wide state (UserDefaults keys, the server list) are `.serialized`, and tests never assert on counts other suites can change.
- Nothing reaches the network. Plugin search and install, Java and server jar downloads and release lists are tested in the Rust core against a local HTTP server, not from Swift.
- All test targets run in one process (`MCVectorPackageTests`), so a `MCVectorCoreTests` test must not assume the core is stopped.

Run everything with `native/test.sh`, or one area with `native/test.sh --filter <SuiteName>`.

## License

Everything under `native/` is licensed under the GNU General Public License v3.0 or later (see [LICENSE](LICENSE)), except the AI assistant and the GlassIntroKit copy described below. The shared Rust crates (`crates/`) and the Tauri edition stay under the MIT License in the repository root.

The AI assistant (`Sources/AIAssistantCore/` and `Sources/AIAssistantUI/`) is a modified version of **Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app**, licensed under the GNU Affero General Public License v3.0 with additional terms under section 7 (see `LICENSE`, `NOTICE.md` and `THIRD_PARTY_NOTICES.md` in each folder). It is not the original Droppy Code and is not made by, endorsed by, or affiliated with Droppy or Jordy Spruit. Because the native app links these parts, **the native app as distributed is conveyed under the terms of the AGPLv3**; the rest of `native/` stays GPLv3-or-later, which is compatible.

`Sources/GlassIntroKit/` is a modified copy of **[GlassIntroKit](https://github.com/Jiaxu-Li/GlassIntroKit) by Jiaxu Li**, licensed under the Apache License 2.0 (see `LICENSE` and `NOTICE` there), which may be combined with (A)GPLv3 code. Say so at the top of every file of the copy you change, as the ones changed so far do, and do not reformat it: `swift-format` and SwiftLint skip the folder.
