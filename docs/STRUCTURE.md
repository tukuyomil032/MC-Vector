# Structure

How the repository is laid out, how the app is connected at run time, and where its data is saved. [All documents](README.md)

MC-Vector has two editions in one repository. The Native edition is a SwiftUI app for macOS in `native/`. The Tauri edition is a React app for macOS and Windows in `src/` and `src-tauri/`. Both use the same Rust core in `crates/mcvector-core` and the same data.

- [The repository](#the-repository)
- [At run time](#at-run-time)
- [From a click to the core](#from-a-click-to-the-core)
- [Swift modules](#swift-modules)
- [Folders of the app](#folders-of-the-app)
- [Folders of the core](#folders-of-the-core)
- [Where data is saved](#where-data-is-saved)
- [Where tests are](#where-tests-are)
- [Where to change what](#where-to-change-what)
- [Rules to keep](#rules-to-keep)

## The repository

| Folder | Content |
|---|---|
| `native/` | The Native edition: SwiftUI, macOS 15 or later |
| `crates/mcvector-core/` | Servers, files, backups, Java, plugins and ngrok, used by both editions |
| `crates/mcvector-ffi/` | The Swift-facing API of the core, made with UniFFI |
| `src/` | The Tauri edition's React interface |
| `src-tauri/` | The Tauri edition's Rust commands and app setup |
| `tests/` | Tests of the Tauri edition |
| `scripts/` | Releases, changelogs, version lists and the check of these documents |
| `Casks/` | Homebrew Casks of both editions |
| `docs/` | These documents |
| `web/` | The documentation website, made with Astro and Starlight |
| `spec/` | Design decisions, starting at `spec/ADR-000-index.md` |
| `.github/workflows/` | CI and releases |

## At run time

```mermaid
flowchart TD
    subgraph Native["Native edition"]
        V[SwiftUI views] --> M["Models<br/>AppState, ServerRuntime"]
        M --> CC[CoreClient]
        V --> CC
        AI[AI assistant] --> CC
        CC --> FFI["mcvector-ffi<br/>UniFFI"]
    end
    subgraph Tauri["Tauri edition"]
        R[React components] --> L["src/lib wrappers"]
        L --> T["Tauri commands"]
    end
    FFI --> CORE["mcvector-core"]
    T --> CORE
    CORE --> D[("Shared data folder")]
    CORE --> J[Java and ngrok processes]
    CORE --> N["Download sites"]
```

- **The Native app is one process.** The Rust core is a static library inside it, so there is no helper to start or to find.
- **Servers are child processes.** The core starts Java and ngrok, reads their output and stops them.
- **Only one edition runs at a time**, because both use the same data. [APP_LIFECYCLE.md](APP_LIFECYCLE.md) describes the lock.

## From a click to the core

```mermaid
sequenceDiagram
    participant V as View or model
    participant C as CoreClient (Swift)
    participant G as Generated bindings
    participant F as mcvector-ffi (Rust)
    participant K as mcvector-core (Rust)

    V->>C: backups(serverID:)
    C->>G: call away from the main actor
    G->>F: C function
    F->>K: list_backups
    K-->>F: value or CoreError
    F-->>G: record or FfiError
    G-->>C: Swift value or error
    C-->>V: value, or throws CoreError
```

- **`CoreClient` is the only door.** Views and models never call the generated functions. `CoreClient` turns every error into the Swift `CoreError` and keeps blocking work off the main actor.
- **Events come back through observers.** `RuntimeObserver` and the progress observers receive calls from Rust's threads. `CoreClient` passes progress on as an `AsyncStream`.
- **The bindings are generated and committed**, so a change of the API shows up in a pull request. [BUILD.md](BUILD.md#generated-bindings) explains how to renew them.

## Swift modules

`native/Package.swift` defines them. Each one is a folder in `native/Sources/`.

| Module | Role |
|---|---|
| `MCVector` | The app: windows, views and their models |
| `MCVectorCore` | `CoreClient` and the other typed Swift API of the core. `Generated/` holds the UniFFI bindings. |
| `MCVectorFFI` | The C header and the module map of the Rust library |
| `MCVectorEditorKit` | Suggestions, explanations and checks of the file editor, without any view |
| `MCVectorAssistant` | The assistant's server tools, approvals and history |
| `MCPKit` | The small local MCP server that the assistant's tools run on |
| `AIAssistantCore` | The chat engine, modified from Droppy Code |
| `AIAssistantUI` | The chat interface, modified from Droppy Code |
| `GlassIntroKit` | The animation engine of the welcome tour, a modified copy |

Packages from outside:

| Package | Used for |
|---|---|
| [GlassKit](https://github.com/tukuyomil032/GlassKit) | Glass buttons, switches, fields and panels. See [DESIGN.md](DESIGN.md). |
| [FilesKit](https://github.com/tukuyomil032/FilesKit) | The Files view. See [FILES.md](FILES.md). |
| [STTextView](https://github.com/krzyzanowskim/STTextView) and three plugins | The text view of the file editor. See [EDITOR.md](EDITOR.md). |
| [Sparkle](https://sparkle-project.org) | Updates. See [UPDATES.md](UPDATES.md). |
| [Aurora](https://github.com/tornikegomareli/Aurora) | The light around the screen in the welcome tour. See [ONBOARDING.md](ONBOARDING.md). |

Different parts have different licenses. Everything in `native/` is GPL-3.0-or-later, except `AIAssistantCore` and `AIAssistantUI` (AGPL-3.0 with additional terms) and `GlassIntroKit` (Apache-2.0). Because the app links the AGPL parts, the Native app as distributed is under the AGPLv3. The crates and the Tauri edition are MIT. The `LICENSE` and `NOTICE` files in those folders have the full texts.

## Folders of the app

All of them are in `native/Sources/MCVector/`.

| Folder | Content | Document |
|---|---|---|
| `App/` | App-wide state, routes, texts, updates, global shortcuts | [APP_LIFECYCLE.md](APP_LIFECYCLE.md) |
| `Shell/` | The main window and which screen it shows | [APP_LIFECYCLE.md](APP_LIFECYCLE.md) |
| `Sidebar/`, `Toolbar/`, `Feedback/`, `Shared/` | Server list, toolbar and palette, messages, shared parts | [DESIGN.md](DESIGN.md) |
| `AddServer/`, `Runtime/`, `Console/`, `Dashboard/` | Creating and running servers | [SERVERS.md](SERVERS.md) |
| `GeneralSettings/`, `Properties/` | Settings of one server | [SERVER_SETTINGS.md](SERVER_SETTINGS.md) |
| `Backups/` | Backups and their schedule | [BACKUPS.md](BACKUPS.md) |
| `Plugins/` | Searching and installing plugins and mods | [PLUGINS.md](PLUGINS.md) |
| `Users/` | Allowlist, operators and bans | [PLAYERS.md](PLAYERS.md) |
| `Files/` | The connection to FilesKit, the NBT view and the editor | [FILES.md](FILES.md), [EDITOR.md](EDITOR.md) |
| `Proxy/`, `Ngrok/`, `Guides/` | Proxy networks, tunnels and their guides | [NETWORK.md](NETWORK.md) |
| `Assistant/` | The AI assistant's panel and window | [ASSISTANT.md](ASSISTANT.md) |
| `Settings/` | The Settings window | [SETTINGS.md](SETTINGS.md) |
| `Onboarding/`, `WhatsNew/` | Welcome tour, setup guide and What's New | [ONBOARDING.md](ONBOARDING.md) |
| `Capture/`, `Playground/` | Debug builds only: automated runs and the catalog of parts | [CAPTURES.md](CAPTURES.md) |

Other folders in `native/`: `Resources/` (texts, icons, schemas, films), `scripts/` (captures, E2E, generated resources) and `Tests/`.

## Folders of the core

All of them are in `crates/mcvector-core/src/`.

| Module | Content | Document |
|---|---|---|
| `server_creation.rs`, `server_import.rs`, `launch_jar.rs`, `server_process.rs`, `lifecycle.rs`, `registry.rs` | Servers | [SERVERS.md](SERVERS.md) |
| `server_settings.rs`, `properties.rs`, `server_jar.rs`, `server_upgrade/` | Settings of a server and its version | [SERVER_SETTINGS.md](SERVER_SETTINGS.md) |
| `java/`, `java_policy.rs` | Java runtimes | [JAVA.md](JAVA.md) |
| `backups/` | Backups | [BACKUPS.md](BACKUPS.md) |
| `plugins/` | Plugins and mods | [PLUGINS.md](PLUGINS.md) |
| `players.rs` | Player lists | [PLAYERS.md](PLAYERS.md) |
| `proxy_network.rs`, `ngrok/` | Proxies and tunnels | [NETWORK.md](NETWORK.md) |
| `managed_files.rs`, `nbt_view.rs` | Files of a server | [FILES.md](FILES.md) |
| `error.rs`, `managed_path.rs`, `download.rs`, `operations.rs`, `secret_store.rs`, `config.rs`, `paths.rs`, `instance_lock.rs` | Rules that every module follows | [CORE.md](CORE.md) |

## Where data is saved

Both editions use one folder, `~/Library/Application Support/com.tukuyomi032.mcvector` on macOS. Debug builds use `com.tukuyomi032.mcvector.debug`, so development never touches real servers. `MCVECTOR_DATA_DIR` points a debug build of the Native app at another folder. Release builds ignore it.

| In the data folder | Content |
|---|---|
| `server-registry.sqlite3` | Servers and templates |
| `servers/<uuid>/` | The files of one server |
| `backups/<uuid>/` | The backups of one server, with their catalog, tags and notes |
| `java/jdk-<major>/` | Java runtimes that MC-Vector installed |
| `ngrok/` | The ngrok program |
| `config.json` | Language, update channel, the list of Java runtimes and the setting for unverified plugins |
| `.mcvector-instance.lock`, `instance-lock.owner.json` | The lock that keeps the second edition out, and who holds it |

Saved elsewhere:

| Where | Content |
|---|---|
| The Keychain | The ngrok token |
| `UserDefaults` of the Native app | Everything that only concerns its interface, such as layouts, editor options and the command history. [SETTINGS.md](SETTINGS.md#saved-keys) lists the keys. |
| `~/Library/Caches/com.tukuyomi032.mcvector.capture` | Data and logs of automated runs |

## Where tests are

| Tests | Where |
|---|---|
| The core and the FFI crate | `#[cfg(test)]` modules in `crates/`, next to the code |
| Swift | `native/Tests/<Module>Tests/`, with the same folders and names as `native/Sources/` |
| The running Native app | `native/Sources/MCVector/Capture/`, started by `native/scripts/e2e.sh` |
| The Tauri edition | `tests/` and `src-tauri/`, see [TAURI.md](TAURI.md#tests) |

[TESTING.md](TESTING.md) explains how to run them.

## Where to change what

| To change | Start at |
|---|---|
| What a server does when it starts or stops | `crates/mcvector-core/src/server_process.rs` |
| What Swift can ask the core | `crates/mcvector-ffi/src/lib.rs`, then `native/Sources/MCVectorCore/CoreClient.swift` |
| A text | `src/i18n/locales/` or `native/Resources/native-strings.json`, see [LOCALIZATION.md](LOCALIZATION.md) |
| A screen of the main window | `AppRoute.swift` and `ContentRouter.swift` |
| A toolbar button or a palette command | `native/Sources/MCVector/Toolbar/` |
| A setting of the app | `native/Sources/MCVector/Settings/`, see [SETTINGS.md](SETTINGS.md) |
| An entry of `server.properties` | `native/Resources/PropertiesLayout.json`, see [SERVER_SETTINGS.md](SERVER_SETTINGS.md) |
| Suggestions in the file editor | `native/Resources/ConfigSchemas/`, see [EDITOR.md](EDITOR.md) |
| What the assistant can do | `native/Sources/MCVectorAssistant/Tools/`, see [ASSISTANT.md](ASSISTANT.md) |
| The list of Minecraft versions | `src/renderer/constants/versionOptions.ts`, then `native/scripts/sync-versions.ts` |
| The look of glass controls | The GlassKit package, see [DESIGN.md](DESIGN.md) |
| The file browser | The FilesKit package, see [FILES.md](FILES.md) |

## Rules to keep

- **Put server logic into the core**, not into Swift or TypeScript, so that both editions get it.
- **Keep `mcvector-core` free of Tauri.** It must not depend on `tauri` or a Tauri plugin, because the Native app links it too.
- **Call the core through `CoreClient`.** It is the place that converts errors and leaves the main actor.
- **Save interface settings in `UserDefaults` and shared ones in `config.json`.** Only what the other edition also reads belongs into the shared file.

Related: [APP_LIFECYCLE.md](APP_LIFECYCLE.md), [CORE.md](CORE.md), [DEVELOPMENT.md](DEVELOPMENT.md), [TAURI.md](TAURI.md).
