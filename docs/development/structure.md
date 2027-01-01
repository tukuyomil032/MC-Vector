# How the repository is laid out

```
MC-Vector/
├─ native/       Native edition: SwiftUI, macOS only
├─ src/          Tauri edition: React interface
├─ src-tauri/    Tauri edition: Rust commands and app setup
├─ crates/       Rust code both editions share
│  ├─ mcvector-core/   servers, files, backups, Java, plugins, ngrok
│  └─ mcvector-ffi/    the Swift-facing API of the core (UniFFI)
├─ tests/        tests of the Tauri edition
├─ scripts/      releases, changelogs and version lists
├─ Casks/        Homebrew Casks of both editions
├─ docs/         these documents
├─ web/          the documentation website
└─ spec/         design decisions (start with ADR-000-index.md)
```

## Two editions, one core

- Both editions read and write the **same data** (`~/Library/Application Support/com.tukuyomi032.mcvector`).
- Only **one edition can run at a time**. The second one shows a dialog (bring the running one to the front, or quit) and exits without touching any data.
- Debug builds of both editions use `com.tukuyomi032.mcvector.debug` instead, so development never touches your real servers.

`mcvector-core` never depends on Tauri. Put server logic there, not in Swift or TypeScript, so both editions get it. When you change what Swift can call, see [Generated bindings](native-build.md#generated-bindings).

## The Native app

```
native/
├─ build.sh  run.sh  test.sh
├─ scripts/              captures, E2E, films, generated resources
├─ Resources/            texts, icons, tour films, Info.plist template
├─ Sources/
│  ├─ MCVector/          the app: one folder per screen
│  ├─ MCVectorCore/      typed Swift API over the Rust core (+ Generated/)
│  ├─ MCVectorFFI/       C header and module map for the Rust library
│  ├─ MCVectorEditorKit/ suggestions, explanations and checks of the file editor
│  ├─ MCVectorAssistant/ the assistant's server tools, approvals and history
│  ├─ MCPKit/            the local MCP server those tools run on
│  ├─ AIAssistantCore/   chat engine, modified from Droppy Code (AGPL-3.0)
│  ├─ AIAssistantUI/     chat interface, modified from Droppy Code (AGPL-3.0)
│  └─ GlassIntroKit/     welcome tour animation, modified copy (Apache-2.0)
└─ Tests/                one test target per module, laid out like Sources/
```

The Native edition keeps the Tauri edition's screens and features, but it is a Mac app: it follows Apple's Human Interface Guidelines and uses the standard SwiftUI and macOS components (sidebar list, system sidebar toggle, toolbar items, toolbar search, `Form`, `Table`, sheets, alerts, context menus, `ContentUnavailableView`). Do not recreate web widgets or the web color theme.

Glass controls and the Files view come from [GlassKit and FilesKit](glasskit-and-fileskit.md).

## The Tauri app

React components call typed wrappers in `src/lib/`, which call the Rust commands in `src-tauri/src/commands/`. Components never call `invoke()` themselves. The website describes this in more depth: [Architecture](../../web/src/content/docs/dev/architecture.mdx).

| Part | Made with |
| --- | --- |
| Interface | React 19, TypeScript, Vite, Tailwind CSS 3 (utilities only) |
| Components | Arc UI, kept in `src/components/arc/`, with Lucide icons and Motion |
| Design tokens | `src/components/arc/foundation.css` and `src/styles/`, dark only |
| State | Zustand |
| Editor and console | Monaco Editor, xterm.js |
| App and commands | Tauri 2, Rust |
| Tools | Bun, just, Oxlint, Oxfmt, rustfmt, Lefthook |
