# Development

How to set up the repository, run both editions, and check a change before committing. [All documents](README.md)

One repository holds two editions of MC-Vector: the Native edition for macOS in `native/`, and the Tauri edition in `src/` and `src-tauri/`. Both use the Rust code in `crates/`. [STRUCTURE.md](STRUCTURE.md) shows how the parts fit together.

- [Native edition](#native-edition)
- [Tauri edition](#tauri-edition)
- [Website](#website)
- [Your data while developing](#your-data-while-developing)
- [Checks](#checks)
- [Commits and pull requests](#commits-and-pull-requests)
- [Documents](#documents)

```sh
git clone https://github.com/tukuyomil032/MC-Vector.git
cd MC-Vector
```

## Native edition

Needs macOS 15 or later, Xcode 26 (Swift 6.2), and Rust through [rustup](https://rustup.rs/).

| To | Run |
|---|---|
| Build and open the debug app | `native/run.sh` |
| Open it again without building | `native/run.sh --no-build` |
| Build only | `native/build.sh` |
| Run the tests and the checks for generated files | `native/test.sh` |
| Check the running app | `native/scripts/e2e.sh --offline` |

The log appears in the terminal, and Ctrl-C ends the app. Always use these scripts instead of `swift build` or Xcode, see [BUILD.md](BUILD.md). Scripts that update generated files and the Git hooks also need [Bun](https://bun.sh/).

## Tauri edition

Needs Node.js 20.19 or later, or 22.12 or later, Bun 1.4.2, Rust 1.89 or later, and [Tauri's prerequisites](https://tauri.app/start/prerequisites/). [just](https://github.com/casey/just) is optional.

```sh
bun install
bun run tauri:dev
```

| To | Run | With just |
|---|---|---|
| Start the app | `bun run tauri:dev` | `just dev-app` |
| Start the interface in a browser | `bun run dev` | `just dev-web` |
| Check lint and format | `bun run check` | `just check` |
| Fix lint and format | `bun run check:fix` | |
| Check the format of Rust | `bun run rustfmt:check` | `just rustfmt-check` |
| Run all checks above | | `just check-all` |
| Run the tests | `bun run test`, then `cargo test` in `src-tauri/` | `just test` |
| Build the interface | `bun run build` | `just build` |
| Build the app | `bun run tauri:build` | `just tauri-build` |
| Build the packaged debug app | `bun run tauri:build:debug` | |
| Update the list of Minecraft versions | | `just update-minecraft-versions` |
| Install the recommended VS Code extensions | `bun run install:extensions` | `just install-extensions` |
| Delete build output | `bun run clean:artifacts` | `just clean` |

Built apps are in `src-tauri/target/release/bundle/`.

**In the browser:** `bun run dev` serves the interface at `https://mc-vector.localhost`. Run `just setup` once before. It installs the dependencies, runs the checks, and adds a local certificate and the name to the hosts file, which needs an administrator password. Without this, use `bun run dev:plain` and `http://localhost:5173`.

## Website

The [documentation site](https://mc-vector-docs.vercel.app/) for users is in `web/` (Astro and Starlight).

```sh
bun run --filter @mc-vector/docs dev
```

`web/CLAUDE.md` has the rules for its pages. A push to `main` publishes it.

## Your data while developing

- **Debug builds have their own data folder**, `com.tukuyomi032.mcvector.debug`, so your real servers are safe. Both editions use the same one.
- **`MCVECTOR_DATA_DIR`** makes the debug app use another folder.
- **Only one edition runs at a time**, see [APP_LIFECYCLE.md](APP_LIFECYCLE.md#one-edition-at-a-time).

## Checks

| Changed | Run |
|---|---|
| Swift | `native/test.sh --swift-only` |
| `crates/` | `native/test.sh --rust-only`, then `cargo test` in `src-tauri/` |
| The public functions of `crates/mcvector-ffi` | `native/build.sh`, then commit the [generated bindings](BUILD.md#generated-bindings) |
| Texts | `bun native/scripts/sync-strings.ts`, see [LOCALIZATION.md](LOCALIZATION.md) |
| `src/` | `bun run check`, `bun run test`, `bun run build` |
| `src-tauri/` | `bun run rustfmt:check`, `cargo test` in `src-tauri/` |

[Lefthook](https://github.com/evilmartians/lefthook) checks the format of staged files before each commit: `oxfmt` and `oxlint` for TypeScript, `cargo fmt` for Rust, and Xcode's `swift-format` with SwiftLint for Swift. `bun install` sets it up. Generated files and copied modules are left as they are.

## Commits and pull requests

- **One commit for one task**, with a message in English and a prefix such as `feat:` or `fix:`. The prefix decides where the change appears in the changelog. See [CONTRIBUTING.md](../CONTRIBUTING.md#commit-messages).
- **Tests belong in the same commit** as the change, see [TESTING.md](TESTING.md).

## Documents

Each feature has one document in `docs/`. When a change makes a sentence wrong, change the document in the same pull request. Describe the app as it is, and name only files and types that exist. `bun run docs:check` finds broken links and files that are gone.

Related: [STRUCTURE.md](STRUCTURE.md), [BUILD.md](BUILD.md), [TESTING.md](TESTING.md), [TAURI.md](TAURI.md).
