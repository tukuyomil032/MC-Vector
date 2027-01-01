# Tauri edition

How the Tauri edition is built up, what it shares with the Native edition, and where to read more. [All documents](README.md)

This is the edition for macOS and Windows, with an interface in React and a backend in Rust. The website describes it in more detail: [Architecture](https://mc-vector-docs.vercel.app/dev/architecture/) for developers, and the [guide](https://mc-vector-docs.vercel.app/) for users. Its source is in `web/`.

- [Made with](#made-with)
- [Folders](#folders)
- [From the interface to Rust](#from-the-interface-to-rust)
- [What both editions share](#what-both-editions-share)
- [Differences](#differences)
- [Adding a command](#adding-a-command)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Made with

| Part | Made with |
|---|---|
| Interface | React 19, TypeScript, Vite, Tailwind CSS 3 |
| Components | Arc UI in `src/components/arc/`, Lucide icons, Motion |
| Colors and sizes | `src/components/arc/foundation.css` and `src/styles/`, dark only |
| State | Zustand |
| Editor and console | Monaco Editor, xterm.js |
| Backend | Tauri 2, Rust |
| Tools | Bun, just, Oxlint, Oxfmt, rustfmt, Lefthook |

## Folders

| Folder | Content |
|---|---|
| `src/renderer/components/` | Views and dialogs |
| `src/lib/` | One typed function for each Rust command |
| `src/store/` | State: servers, settings, interface, console, metrics, backups |
| `src/i18n/locales/` | Texts in English and Japanese. The Native edition uses them too. |
| `src-tauri/src/commands/` | The commands, by area |
| `src-tauri/src/state/` | Locks for operations, secrets |
| `src-tauri/src/plugin_catalog/`, `plugin_installer/` | Searching and installing plugins |
| `src-tauri/capabilities/` | Which plugins of Tauri the interface may use |
| `tests/` | Tests of the interface |

## From the interface to Rust

```mermaid
flowchart LR
    view[React component] --> lib[src/lib]
    lib -->|invoke| cmd[Tauri command]
    cmd --> core[mcvector-core]
    core --> os[Files, processes, network]
    cmd -->|events| lib
```

- **Components call only functions from `src/lib/`**, and never `invoke()` themselves.
- **Rust reports changes with events**, such as `server-log`, `server-status-change` and `backup-progress`.
- **The interface sends ids and relative paths.** Rust finds the folder and checks every value, so the interface cannot reach files outside.

## What both editions share

- **The Rust core** in `crates/mcvector-core`. The commands add what belongs to Tauri, such as events and dialogs. See [CORE.md](CORE.md).
- **All data:** servers, backups, templates, Java and `config.json`. See [STRUCTURE.md](STRUCTURE.md#where-data-is-saved). This is why only one edition runs at a time, see [APP_LIFECYCLE.md](APP_LIFECYCLE.md#one-edition-at-a-time).
- **Texts**, see [LOCALIZATION.md](LOCALIZATION.md).
- **The list of Minecraft versions** in `src/renderer/constants/versionOptions.ts`. Run `bun native/scripts/sync-versions.ts` after changing it.

The documents on features, such as [SERVERS.md](SERVERS.md) and [BACKUPS.md](BACKUPS.md), describe the Native edition's views and the shared core.

## Differences

| | Native | Tauri |
|---|---|---|
| Systems | macOS 15 or later | macOS 10.15 or later, Windows |
| Interface | SwiftUI, light and dark | React, dark |
| Editor | STTextView | Monaco |
| AI assistant | Yes | No |
| Updates | Sparkle | Tauri's updater, see [UPDATES.md](UPDATES.md#tauri-edition) |

## Adding a command

1. Put the logic into `crates/mcvector-core`, so that both editions can use it.
2. Add a command in `src-tauri/src/commands/` that calls it, and register it in `src-tauri/src/lib.rs`.
3. Add it to `src/lib/tauri-command-allowlist.ts`, and write a typed function in `src/lib/`.
4. Add tests in `tests/lib/` and in Rust.

## Rules to keep

- **Use Arc UI and its tokens** for new parts. Tailwind is for layout only.
- **Check every value in Rust**, even if the interface checked it.
- **Run `bun run build` after a refactoring.**

Commands for starting and building are in [DEVELOPMENT.md](DEVELOPMENT.md#tauri-edition).

## Tests

| What | Where | Run |
|---|---|---|
| Functions, components, state | `tests/lib/`, `tests/renderer/`, `tests/store/` | `bun run test` |
| The interface in a browser | `tests/e2e/` | `bun run e2e` |
| The real app | `scripts/tauri-smoke-e2e.mjs` | `bun run test:tauri:e2e` |
| Real plugin sites | `tests/live/` | `bun run test:provider:live` |
| Commands | `src-tauri/src/`, `src-tauri/tests/` | `cargo test` in `src-tauri/` |

Related: [STRUCTURE.md](STRUCTURE.md), [CORE.md](CORE.md), [DEVELOPMENT.md](DEVELOPMENT.md), [UPDATES.md](UPDATES.md).
