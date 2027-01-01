# Building the Native edition

How the Native app is built and signed, and which files are generated. [All documents](README.md)

`native/build.sh` does the whole build. The Tauri edition is built with `bun run tauri:build`, see [TAURI.md](TAURI.md).

- [Requirements](#requirements)
- [Scripts](#scripts)
- [Steps of a build](#steps-of-a-build)
- [Where output goes](#where-output-goes)
- [Signing](#signing)
- [Version](#version)
- [Generated bindings](#generated-bindings)
- [Other generated files](#other-generated-files)
- [Local packages](#local-packages)
- [Rules to keep](#rules-to-keep)

## Requirements

- macOS 15 or later
- Xcode 26 or its Command Line Tools (Swift 6.2)
- Rust (stable) through rustup
- For both processors: `rustup target add x86_64-apple-darwin aarch64-apple-darwin`

## Scripts

They work from any folder.

| Script | What it does | Options |
|---|---|---|
| `native/build.sh` | Builds the app | `--release`, `--universal` (Intel and Apple silicon), `--clean`, `--verbose` |
| `native/run.sh` | Builds the app and runs it in the terminal | `--release`, `--no-build` |
| `native/test.sh` | Runs the tests, see [TESTING.md](TESTING.md) | See there |

`VERBOSE=1` shows the output of every tool, and `NO_COLOR=1` turns off colors. Otherwise the output goes into log files, and the last 40 lines appear if a step fails.

## Steps of a build

```mermaid
flowchart LR
    check[1. Check tools] --> rust[2. Rust core]
    rust --> bindings[3. Swift bindings]
    bindings --> swift[4. Swift]
    swift --> app[5. Put the app together and sign it]
```

The Swift package links the Rust library from step 2. This is why `swift build` alone and Xcode do not work.

Step 5 copies what Swift packages cannot bring along: the texts, icons, config schemas, themes, the colors of the editor's languages, the videos of the tour, and Sparkle.

## Where output goes

Everything goes into `native/.build/`. Nothing is written to Xcode's DerivedData, `~/Library/Caches` or `/tmp`, and the scripts refuse to write elsewhere. To start over, delete the folder or use `--clean`.

| Path in `native/.build/` | Content |
|---|---|
| `app/MC-Vector Native.app` | The app |
| `logs/` | Logs of each step |
| `dsym/MCVector.dSYM` | Debug symbols of a release build |

Only the [generated bindings](#generated-bindings) are written into the source folders.

## Signing

macOS connects permissions such as Accessibility or access to Documents with an app's signature. An ad-hoc signature changes with every build, so the permission is lost each time. `build.sh` therefore looks for a signature in this order:

1. Release builds are always signed ad-hoc, since a local certificate means nothing on other Macs.
2. `MCVECTOR_SIGN_IDENTITY`, if it is set. `-` means ad-hoc.
3. A certificate named `MC-Vector Dev` in the keychain.
4. Otherwise ad-hoc, with a warning. CI builds this way.

To create the certificate once for your Mac:

1. Open Keychain Access and choose Certificate Assistant › Create a Certificate from the app menu.
2. Enter the name `MC-Vector Dev`, the identity type Self-Signed Root and the certificate type Code Signing.
3. Turn on "Let me override defaults" and set the validity to 3650 days. Leave the rest as it is, and save it in the login keychain.
4. Check it with `security find-identity -p codesigning`. "Not trusted" is fine here.
5. During the next build, answer the question of `codesign` with Always Allow.

## Version

`native/version.env` has the version, and `MCVECTOR_APP_VERSION` replaces it for one build. The build number is the number of Git commits. Sparkle uses it to order updates, see [UPDATES.md](UPDATES.md).

Release builds also remove the symbols from the program and keep them in `native/.build/dsym/`. [RELEASES.md](RELEASES.md#reading-a-crash-report) explains how to use them.

## Generated bindings

UniFFI writes Swift code for the functions of `crates/mcvector-ffi`. These files are committed, so a pull request shows changes of the interface:

- `native/Sources/MCVectorCore/Generated/`
- `native/Sources/MCVectorFFI/MCVectorFFI.h`

After changing a public function there, run `native/build.sh` and commit the files with the Rust change. `native/test.sh --check-bindings` fails if they are out of date. `module.modulemap` beside the header is written by hand.

## Other generated files

| File | Made by | After changing |
|---|---|---|
| `native/Resources/Localizable.xcstrings` | `bun native/scripts/sync-strings.ts` | Texts, see [LOCALIZATION.md](LOCALIZATION.md) |
| `native/Resources/minecraft-versions.json` | `bun native/scripts/sync-versions.ts` | `src/renderer/constants/versionOptions.ts` |
| `native/Sources/GlassIntroKit/Shaders/WelcomeScene.metallib` | `native/scripts/build-shaders.sh` | `WelcomeScene.metal` beside it |
| Minecraft's folder icons in `native/Resources/MaterialIcons/` | `bun native/scripts/build-folder-icons.ts` | The list of icons in the script |
| Videos in `native/Resources/Tour/` | `native/scripts/tour-videos.sh` | Views that they show, see [ONBOARDING.md](ONBOARDING.md#recording-the-videos) |

The first two have an option `--check`, which only compares.

## Local packages

GlassKit and FilesKit are packages of their own. To try a change of one of them in the app before it is released, run this in the repository's root:

```sh
swift package --package-path native --scratch-path native/.build/swift edit GlassKit --path <path to GlassKit>
native/build.sh
```

To go back to the released version:

```sh
swift package --package-path native --scratch-path native/.build/swift unedit GlassKit
```

Both path options are needed. Without them, SwiftPM does not change the build that `build.sh` uses. For FilesKit, replace the name. The link that SwiftPM creates in `native/Packages/` is ignored by Git.

## Rules to keep

- **Keep all output in `native/.build/`.**
- **Never edit a generated file.** Change its source and run its script.
- **Put a new resource into `build.sh`**, which copies it into the app. Resource bundles of Swift packages cannot be used in the signed app.
- **GlassKit and FilesKit are at 0.x**, where a minor version may break something. `Package.swift` allows only patch updates, so raise them by hand.

Related: [DEVELOPMENT.md](DEVELOPMENT.md), [TESTING.md](TESTING.md), [RELEASES.md](RELEASES.md), [STRUCTURE.md](STRUCTURE.md).
